import Foundation
import Metal

@MainActor
final class TunnelRenderer {
    private struct FrameUniforms {
        var resolution: SIMD2<Float>
        var blockOffset: Float
        var block: UInt32
        var seed: SIMD2<UInt32>
        var spokesPerRing: UInt32
        var specksPerCell: UInt32
        var turnLoad: Float
        var cameraMotion: Float
        var cameraElapsed: Float
        var wallTransparency: Float
        var wallMaterial: UInt32
        var rootAmount: Float
        var goldAmount: Float
        var silverAmount: Float
        var pastBranchFrequencies: SIMD4<Float>
        var branchFrequencies: SIMD4<Float>
        var gemstoneAmount: Float
        var hallStart: Float
        var hallSeed: UInt32
        var hallTime: Float
        var hallEarly: UInt32
        var hallCenterpieceRadius: Float

        var showsRoots: Bool {
            rootAmount > 0 && (wallMaterial == TunnelPalette.WallMaterial.dirt.rawValue
                || wallMaterial == TunnelPalette.WallMaterial.dirtAndStone.rawValue)
        }

        var showsHall: Bool {
            let along = blockOffset - hallStart
            return hallSeed != 0 && along >= -310 && along < 795
        }

        var hasSolidDetails: Bool { showsRoots || showsHall }
    }

    private struct WallLayers {
        let accumulation: MTLTexture
        let transmission: MTLTexture
    }

    private static let spokes = 128
    // Match the shared junction rings and extra side-passage rings in wallVertex.
    private static let junctionSections = 96
    private static let armSections = 32
    private static let particleCells = 156
    // Match the dimensions and three strands per cell in rootVertex.
    private static let rootCells = 12
    private static let rootInstances = rootCells * 3
    private static let wallIndices = tubeIndices(spokes: spokes, sections: junctionSections + armSections)
    private static let rootIndices = tubeIndices(spokes: 9, sections: 26)
    private static let hallFurnishings = HallFurnishings()

    private static func tubeIndices(spokes: Int, sections: Int) -> [UInt16] {
        let row = spokes + 1
        var indices: [UInt16] = []
        indices.reserveCapacity(sections * spokes * 6)
        for section in 0..<sections {
            for spoke in 0..<spokes {
                let a = UInt16(section * row + spoke)
                let b = a + UInt16(row)
                indices.append(contentsOf: [a, b, a + 1, a + 1, b, b + 1])
            }
        }
        return indices
    }

    private let queue: MTLCommandQueue
    private let cameraPipeline: MTLComputePipelineState
    private let cameraState: MTLBuffer
    private let wallPipeline: MTLRenderPipelineState
    private let rootPipeline: MTLRenderPipelineState
    private let hallWallPipeline: MTLRenderPipelineState
    private let hallStonePipeline: MTLRenderPipelineState
    private let hallFlamePipeline: MTLRenderPipelineState
    private let hallFurnishingPipeline: MTLRenderPipelineState
    private let particlePipeline: MTLRenderPipelineState
    private let wallDepthPipeline: MTLRenderPipelineState
    private let translucentWallPipeline: MTLRenderPipelineState
    private let wallCompositePipeline: MTLRenderPipelineState
    private let translucentParticlePipeline: MTLRenderPipelineState
    private let wallDepth: MTLDepthStencilState
    private let particleDepth: MTLDepthStencilState
    private let indexBuffer: MTLBuffer
    private let rootIndexBuffer: MTLBuffer
    private let hallFurnishingBuffer: MTLBuffer
    private var depthTexture: MTLTexture?
    private var solidDepthTexture: MTLTexture?
    private var wallLayers: WallLayers?
    private var lastCameraTime: TimeInterval?

    init(device: MTLDevice, colorFormat: MTLPixelFormat, bundle: Bundle) throws {
        guard let queue = device.makeCommandQueue() else {
            throw RendererError.deviceUnavailable
        }
        self.queue = queue

        let library = try device.makeDefaultLibrary(bundle: bundle)
        // The shader's camera state stores four aligned pose vectors and two motion vectors.
        let cameraStateSize = 6 * MemoryLayout<SIMD4<Float>>.stride
        guard let updateCamera = library.makeFunction(name: "updateCamera"),
              let state = device.makeBuffer(length: cameraStateSize, options: .storageModePrivate) else {
            throw RendererError.resourcesUnavailable
        }
        cameraPipeline = try device.makeComputePipelineState(function: updateCamera)
        cameraState = state

        let wall = MTLRenderPipelineDescriptor()
        wall.label = "Tunnel walls"
        wall.vertexFunction = library.makeFunction(name: "wallVertex")
        wall.fragmentFunction = library.makeFunction(name: "wallFragment")
        wall.colorAttachments[0].pixelFormat = colorFormat
        wall.depthAttachmentPixelFormat = .depth32Float
        wallPipeline = try device.makeRenderPipelineState(descriptor: wall)
        wall.label = "Solid hall walls through translucent rock"
        wall.fragmentFunction = library.makeFunction(name: "solidHallWallFragment")
        hallWallPipeline = try device.makeRenderPipelineState(descriptor: wall)

        let roots = MTLRenderPipelineDescriptor()
        roots.label = "Roots inside the tunnel"
        roots.vertexFunction = library.makeFunction(name: "rootVertex")
        roots.fragmentFunction = library.makeFunction(name: "rootFragment")
        roots.colorAttachments[0].pixelFormat = colorFormat
        roots.depthAttachmentPixelFormat = .depth32Float
        rootPipeline = try device.makeRenderPipelineState(descriptor: roots)

        let hall = MTLRenderPipelineDescriptor()
        hall.label = "Grand hall pillars and torch brackets"
        hall.vertexFunction = library.makeFunction(name: "hallStructureVertex")
        hall.fragmentFunction = library.makeFunction(name: "hallStructureFragment")
        hall.colorAttachments[0].pixelFormat = colorFormat
        hall.depthAttachmentPixelFormat = .depth32Float
        hallStonePipeline = try device.makeRenderPipelineState(descriptor: hall)

        hall.label = "Grand hall furnishings"
        hall.vertexFunction = library.makeFunction(name: "hallFurnishingVertex")
        hall.fragmentFunction = library.makeFunction(name: "hallFurnishingFragment")
        hallFurnishingPipeline = try device.makeRenderPipelineState(descriptor: hall)
        guard let furnishings = Self.hallFurnishings.vertices.withUnsafeBytes({ bytes in
            guard let address = bytes.baseAddress else { return nil as MTLBuffer? }
            return device.makeBuffer(bytes: address, length: bytes.count)
        }) else { throw RendererError.resourcesUnavailable }
        hallFurnishingBuffer = furnishings

        hall.label = "Grand hall torch flames"
        hall.vertexFunction = library.makeFunction(name: "hallFlameVertex")
        hall.fragmentFunction = library.makeFunction(name: "hallFlameFragment")
        hall.colorAttachments[0].isBlendingEnabled = true
        hall.colorAttachments[0].sourceRGBBlendFactor = .one
        hall.colorAttachments[0].destinationRGBBlendFactor = .one
        hall.colorAttachments[0].sourceAlphaBlendFactor = .zero
        hall.colorAttachments[0].destinationAlphaBlendFactor = .one
        hallFlamePipeline = try device.makeRenderPipelineState(descriptor: hall)

        wall.label = "Nearest tunnel wall depth"
        wall.fragmentFunction = nil
        wall.colorAttachments[0].pixelFormat = .invalid
        wallDepthPipeline = try device.makeRenderPipelineState(descriptor: wall)

        wall.label = "Translucent tunnel wall layers"
        wall.fragmentFunction = library.makeFunction(name: "translucentWallFragment")
        wall.depthAttachmentPixelFormat = .invalid
        let accumulation = wall.colorAttachments[0]!
        accumulation.pixelFormat = .rgba16Float
        accumulation.isBlendingEnabled = true
        accumulation.sourceRGBBlendFactor = .one
        accumulation.destinationRGBBlendFactor = .one
        accumulation.sourceAlphaBlendFactor = .one
        accumulation.destinationAlphaBlendFactor = .one

        let transmission = wall.colorAttachments[1]!
        transmission.pixelFormat = .r16Float
        transmission.isBlendingEnabled = true
        transmission.sourceRGBBlendFactor = .zero
        transmission.destinationRGBBlendFactor = .oneMinusSourceColor
        translucentWallPipeline = try device.makeRenderPipelineState(descriptor: wall)

        let composite = MTLRenderPipelineDescriptor()
        composite.label = "Composite tunnel walls"
        composite.vertexFunction = library.makeFunction(name: "wallCompositeVertex")
        composite.fragmentFunction = library.makeFunction(name: "wallCompositeFragment")
        composite.colorAttachments[0].pixelFormat = colorFormat
        composite.colorAttachments[0].isBlendingEnabled = true
        composite.colorAttachments[0].sourceRGBBlendFactor = .one
        composite.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        composite.colorAttachments[0].sourceAlphaBlendFactor = .zero
        composite.colorAttachments[0].destinationAlphaBlendFactor = .one
        wallCompositePipeline = try device.makeRenderPipelineState(descriptor: composite)

        let particles = MTLRenderPipelineDescriptor()
        particles.label = "Tunnel particles"
        particles.vertexFunction = library.makeFunction(name: "particleVertex")
        particles.fragmentFunction = library.makeFunction(name: "particleFragment")
        particles.colorAttachments[0].pixelFormat = colorFormat
        particles.depthAttachmentPixelFormat = .depth32Float
        particles.colorAttachments[0].isBlendingEnabled = true
        particles.colorAttachments[0].sourceRGBBlendFactor = .one
        particles.colorAttachments[0].destinationRGBBlendFactor = .one
        particles.colorAttachments[0].sourceAlphaBlendFactor = .zero
        particles.colorAttachments[0].destinationAlphaBlendFactor = .one
        particlePipeline = try device.makeRenderPipelineState(descriptor: particles)
        particles.label = "Particles through translucent tunnel walls"
        particles.fragmentFunction = library.makeFunction(name: "translucentParticleFragment")
        particles.depthAttachmentPixelFormat = .invalid
        translucentParticlePipeline = try device.makeRenderPipelineState(descriptor: particles)

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let wallDepth = device.makeDepthStencilState(descriptor: depth) else {
            throw RendererError.resourcesUnavailable
        }
        self.wallDepth = wallDepth
        depth.isDepthWriteEnabled = false
        guard let particleDepth = device.makeDepthStencilState(descriptor: depth),
              let indices = Self.wallIndices.withUnsafeBytes({ bytes in
                  guard let address = bytes.baseAddress else { return nil as MTLBuffer? }
                  return device.makeBuffer(bytes: address, length: bytes.count)
              }),
              let rootIndices = Self.rootIndices.withUnsafeBytes({ bytes in
                  guard let address = bytes.baseAddress else { return nil as MTLBuffer? }
                  return device.makeBuffer(bytes: address, length: bytes.count)
              }) else {
            throw RendererError.resourcesUnavailable
        }
        self.particleDepth = particleDepth
        indexBuffer = indices
        rootIndexBuffer = rootIndices
    }

    func resetCamera() {
        lastCameraTime = nil
    }

    func encodeFrame(into color: MTLTexture, flight: TunnelFlight, settings: TunnelSettings) -> MTLCommandBuffer? {
        guard let depth = depthAttachment(depthTexture, width: color.width, height: color.height),
              let buffer = queue.makeCommandBuffer() else { return nil }
        depthTexture = depth

        let pass = MTLRenderPassDescriptor()
        var colors = settings.palette.colors(glow: Float(settings.glow))
        let farWall = colors.night * 0.6
        let background = farWall / (1 + 0.42 * farWall)
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(background.x), green: Double(background.y), blue: Double(background.z), alpha: 1
        )
        let elapsed: Float
        if let frameTime = flight.lastTime, let lastCameraTime {
            elapsed = Float(max(0, frameTime - lastCameraTime))
        } else {
            elapsed = -1
        }

        let branchFrequencies = flight.branchFrequencies
        let hall = settings.palette.wallMaterial == .light ? (start: Float(0), seed: UInt32(0), early: false) : flight.grandHall
        var frame = FrameUniforms(
            resolution: SIMD2(Float(color.width), Float(color.height)),
            blockOffset: flight.blockOffset,
            block: flight.block,
            seed: flight.seed,
            spokesPerRing: UInt32(Self.spokes),
            specksPerCell: UInt32(settings.specks.rawValue),
            turnLoad: Float(flight.turnLoad),
            cameraMotion: Float(settings.cameraMotion),
            cameraElapsed: elapsed,
            wallTransparency: Float(settings.wallTransparency),
            wallMaterial: settings.palette.wallMaterial.rawValue,
            rootAmount: Float(settings.rootAmount),
            goldAmount: Float(settings.goldAmount),
            silverAmount: Float(settings.silverAmount),
            pastBranchFrequencies: branchFrequencies.past,
            branchFrequencies: branchFrequencies.ahead,
            gemstoneAmount: Float(settings.gemstoneAmount),
            hallStart: hall.start,
            hallSeed: hall.seed,
            hallTime: Float((flight.lastTime ?? 0).truncatingRemainder(dividingBy: 128)),
            hallEarly: hall.early ? 1 : 0,
            hallCenterpieceRadius: Self.hallFurnishings.centerpiece(for: hall.seed).radius
        )
        guard let cameraEncoder = buffer.makeComputeCommandEncoder() else { return nil }
        cameraEncoder.setComputePipelineState(cameraPipeline)
        cameraEncoder.setBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        cameraEncoder.setBuffer(cameraState, offset: 0, index: 1)
        let oneThread = MTLSize(width: 1, height: 1, depth: 1)
        cameraEncoder.dispatchThreads(oneThread, threadsPerThreadgroup: oneThread)
        cameraEncoder.endEncoding()

        let encoded: Bool
        if settings.wallTransparency > 0 {
            encoded = encodeTranslucentWalls(in: buffer, into: pass, depth: depth, frame: &frame, colors: &colors)
        } else {
            wallLayers = nil
            solidDepthTexture = nil
            encoded = encodeOpaqueWalls(in: buffer, into: pass, depth: depth, frame: &frame, colors: &colors)
        }
        guard encoded else { return nil }
        lastCameraTime = flight.lastTime
        return buffer
    }

    private func bindGeometry(_ encoder: MTLRenderCommandEncoder, frame: inout FrameUniforms) {
        encoder.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setVertexBuffer(cameraState, offset: 0, index: 2)
    }

    private func drawMainPassage(_ encoder: MTLRenderCommandEncoder) {
        var sidePass: UInt32 = 0
        encoder.setVertexBytes(&sidePass, length: MemoryLayout<UInt32>.size, index: 3)
        encoder.drawIndexedPrimitives(
            type: .triangle,
            indexCount: Self.spokes * Self.junctionSections * 6,
            indexType: .uint16,
            indexBuffer: indexBuffer,
            indexBufferOffset: 0,
            instanceCount: 5
        )
    }

    private func drawWallMesh(_ encoder: MTLRenderCommandEncoder) {
        drawMainPassage(encoder)
        var sidePass: UInt32 = 1
        encoder.setVertexBytes(&sidePass, length: MemoryLayout<UInt32>.size, index: 3)
        encoder.drawIndexedPrimitives(
            type: .triangle,
            indexCount: Self.wallIndices.count,
            indexType: .uint16,
            indexBuffer: indexBuffer,
            indexBufferOffset: 0,
            instanceCount: 9
        )
    }

    private func drawRoots(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(rootPipeline)
        encoder.setDepthStencilState(wallDepth)
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: Self.rootIndices.count, indexType: .uint16,
            indexBuffer: rootIndexBuffer, indexBufferOffset: 0, instanceCount: Self.rootInstances
        )
    }

    private func drawHall(_ encoder: MTLRenderCommandEncoder, seed: UInt32) {
        encoder.setRenderPipelineState(hallStonePipeline)
        encoder.setDepthStencilState(wallDepth)
        // Six paired rows. Profiles in GrandHall.h have 16 pillar and 7 bracket rings.
        var piece: UInt32 = 0
        encoder.setVertexBytes(&piece, length: MemoryLayout<UInt32>.size, index: 3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 24 * 15 * 6, instanceCount: 12)
        piece = 1
        encoder.setVertexBytes(&piece, length: MemoryLayout<UInt32>.size, index: 3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 12 * 6 * 6, instanceCount: 12)
        piece = 2
        encoder.setVertexBytes(&piece, length: MemoryLayout<UInt32>.size, index: 3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6 * 24 * 6, instanceCount: 6)
        encoder.setRenderPipelineState(hallFurnishingPipeline)
        encoder.setVertexBuffer(hallFurnishingBuffer, offset: 0, index: 4)
        let range = Self.hallFurnishings.centerpiece(for: seed).vertices
        encoder.drawPrimitives(type: .triangle, vertexStart: range.lowerBound, vertexCount: range.count)
        encoder.setRenderPipelineState(hallFlamePipeline)
        encoder.setDepthStencilState(particleDepth)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 12)
    }

    private func drawParticles(
        _ encoder: MTLRenderCommandEncoder, countPerCell: UInt32, colors: inout TunnelPalette.Colors
    ) {
        encoder.setVertexBytes(&colors, length: MemoryLayout<TunnelPalette.Colors>.stride, index: 1)
        encoder.drawPrimitives(
            type: .triangle, vertexStart: 0, vertexCount: 6,
            instanceCount: Self.particleCells * Int(countPerCell)
        )
    }

    private func encodeOpaqueWalls(
        in buffer: MTLCommandBuffer, into pass: MTLRenderPassDescriptor, depth: MTLTexture,
        frame: inout FrameUniforms, colors: inout TunnelPalette.Colors
    ) -> Bool {
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        bindGeometry(encoder, frame: &frame)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&colors, length: MemoryLayout<TunnelPalette.Colors>.stride, index: 1)
        encoder.setRenderPipelineState(wallPipeline)
        encoder.setDepthStencilState(wallDepth)
        drawWallMesh(encoder)

        if frame.showsRoots {
            drawRoots(encoder)
        }
        if frame.showsHall {
            drawHall(encoder, seed: frame.hallSeed)
        }
        if frame.specksPerCell > 0 {
            encoder.setRenderPipelineState(particlePipeline)
            encoder.setDepthStencilState(particleDepth)
            drawParticles(encoder, countPerCell: frame.specksPerCell, colors: &colors)
        }
        encoder.endEncoding()
        return true
    }

    private func encodeTranslucentWalls(
        in buffer: MTLCommandBuffer, into pass: MTLRenderPassDescriptor, depth: MTLTexture,
        frame: inout FrameUniforms, colors: inout TunnelPalette.Colors
    ) -> Bool {
        guard let layers = layersAttachments(width: depth.width, height: depth.height) else { return false }

        if frame.hasSolidDetails {
            guard let solidDepth = depthAttachment(solidDepthTexture, width: depth.width, height: depth.height) else {
                return false
            }
            solidDepthTexture = solidDepth
            // Draw solid features first so only translucent walls in front of them are composited.
            pass.depthAttachment.texture = solidDepth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = .store
            pass.depthAttachment.clearDepth = 1
            guard let solids = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
            bindGeometry(solids, frame: &frame)
            solids.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            solids.setFragmentBytes(&colors, length: MemoryLayout<TunnelPalette.Colors>.stride, index: 1)
            if frame.showsRoots {
                drawRoots(solids)
            }
            if frame.showsHall {
                solids.setRenderPipelineState(hallWallPipeline)
                solids.setDepthStencilState(wallDepth)
                drawMainPassage(solids)
                drawHall(solids, seed: frame.hallSeed)
            }
            solids.endEncoding()
            pass.depthAttachment.texture = nil
            pass.depthAttachment.loadAction = .dontCare
            pass.depthAttachment.storeAction = .dontCare
            pass.colorAttachments[0].loadAction = .load
        } else {
            solidDepthTexture = nil
        }

        let depthPass = MTLRenderPassDescriptor()
        depthPass.depthAttachment.texture = depth
        depthPass.depthAttachment.loadAction = .clear
        depthPass.depthAttachment.storeAction = .store
        depthPass.depthAttachment.clearDepth = 1
        guard let nearest = buffer.makeRenderCommandEncoder(descriptor: depthPass) else { return false }
        bindGeometry(nearest, frame: &frame)
        nearest.setRenderPipelineState(wallDepthPipeline)
        nearest.setDepthStencilState(wallDepth)
        drawWallMesh(nearest)
        nearest.endEncoding()

        // Accumulate shaded layers and their combined transmission independently of triangle order.
        let layersPass = MTLRenderPassDescriptor()
        layersPass.colorAttachments[0].texture = layers.accumulation
        layersPass.colorAttachments[0].loadAction = .clear
        layersPass.colorAttachments[0].storeAction = .store
        layersPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        layersPass.colorAttachments[1].texture = layers.transmission
        layersPass.colorAttachments[1].loadAction = .clear
        layersPass.colorAttachments[1].storeAction = .store
        layersPass.colorAttachments[1].clearColor = MTLClearColor(red: 1, green: 0, blue: 0, alpha: 0)
        guard let walls = buffer.makeRenderCommandEncoder(descriptor: layersPass) else { return false }
        bindGeometry(walls, frame: &frame)
        walls.setRenderPipelineState(translucentWallPipeline)
        walls.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        walls.setFragmentBytes(&colors, length: MemoryLayout<TunnelPalette.Colors>.stride, index: 1)
        walls.setFragmentTexture(depth, index: 0)
        walls.setFragmentTexture(solidDepthTexture ?? depth, index: 1)
        drawWallMesh(walls)
        walls.endEncoding()

        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(wallCompositePipeline)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&colors, length: MemoryLayout<TunnelPalette.Colors>.stride, index: 1)
        encoder.setFragmentTexture(layers.accumulation, index: 0)
        encoder.setFragmentTexture(layers.transmission, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if frame.specksPerCell > 0 {
            bindGeometry(encoder, frame: &frame)
            encoder.setRenderPipelineState(translucentParticlePipeline)
            encoder.setFragmentTexture(depth, index: 0)
            encoder.setFragmentTexture(solidDepthTexture ?? depth, index: 1)
            drawParticles(encoder, countPerCell: frame.specksPerCell, colors: &colors)
        }
        encoder.endEncoding()
        return true
    }

    private func depthAttachment(_ texture: MTLTexture?, width: Int, height: Int) -> MTLTexture? {
        if let texture, texture.width == width, texture.height == height {
            return texture
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return queue.device.makeTexture(descriptor: descriptor)
    }

    private func layersAttachments(width: Int, height: Int) -> WallLayers? {
        if let wallLayers, wallLayers.accumulation.width == width, wallLayers.accumulation.height == height {
            return wallLayers
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let accumulation = queue.device.makeTexture(descriptor: descriptor)
        descriptor.pixelFormat = .r16Float
        guard let accumulation, let transmission = queue.device.makeTexture(descriptor: descriptor) else {
            return nil
        }
        let layers = WallLayers(accumulation: accumulation, transmission: transmission)
        wallLayers = layers
        return layers
    }
}

enum RendererError: LocalizedError {
    case deviceUnavailable
    case resourcesUnavailable

    var errorDescription: String? {
        switch self {
        case .deviceUnavailable:
            "A Metal graphics device is unavailable."
        case .resourcesUnavailable:
            "Metal couldn’t allocate the tunnel’s graphics resources."
        }
    }
}
