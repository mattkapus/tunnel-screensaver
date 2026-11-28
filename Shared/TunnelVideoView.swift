import AppKit
import AVFoundation
import Metal
import OSLog

@MainActor
final class TunnelVideoView: NSView {
    private let logger = Logger(subsystem: "com.mattkapus.tunnelscreensaver", category: "Video")
    private let videoLayer = AVSampleBufferDisplayLayer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private let videoReceiver: AVSampleBufferVideoRenderer.Receiver
    private let device: MTLDevice
    private let renderer: TunnelRenderer
    private let targetFrameRate: Float
    var settings: TunnelSettings = .original

    private var displayLink: CADisplayLink?
    private var presentationEnabled = false
    private var pixelBufferPool: CVPixelBufferPool?
    private var pixelWidth = 0
    private var pixelHeight = 0
    private var flight = TunnelFlight()
    private var hostStartTime = 0.0
    private var gpuFramesInFlight = 0
    private var runID = 0
    private var framesEnqueued = 0
    private var skippedFrames = 0
    private var lastFrameTime: CFTimeInterval?
    private var longestFrameInterval = 0.0

    private static let colorFormat: MTLPixelFormat = .bgra8Unorm_srgb
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)

    init(bundle: Bundle, framesPerSecond: Int) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw RendererError.deviceUnavailable }
        self.device = device
        renderer = try TunnelRenderer(device: device, colorFormat: Self.colorFormat, bundle: bundle)
        targetFrameRate = Float(framesPerSecond)
        videoReceiver = synchronizer.sampleBufferReceiver(adding: videoLayer.sampleBufferRenderer)
        super.init(frame: .zero)
        videoLayer.videoGravity = .resizeAspect
        videoLayer.backgroundColor = NSColor.black.cgColor
        layer = videoLayer
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("TunnelVideoView is created programmatically.")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDisplayLink()
    }

    func setPresentationEnabled(_ enabled: Bool) {
        presentationEnabled = enabled
        updateDisplayLink()
    }

    func requestGrandHall() {
        if settings.palette.wallMaterial != .light {
            flight.requestGrandHall()
        }
    }

    private func updateDisplayLink() {
        guard presentationEnabled, let window else {
            stopPresentation()
            return
        }
        guard displayLink == nil else { return }

        // The saver can be hosted in a remote window. Synchronize with the screen itself.
        guard let screen = window.screen ?? NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(renderFrame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: targetFrameRate, maximum: targetFrameRate, preferred: targetFrameRate
        )
        let hostTime = CMClock.hostTimeClock.time
        hostStartTime = hostTime.seconds
        synchronizer.setRate(1, time: .zero, atHostTime: hostTime)
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopPresentation() {
        guard let displayLink else { return }
        displayLink.invalidate()
        self.displayLink = nil
        runID += 1
        logPerformance()
        synchronizer.rate = 0
        videoReceiver.flush()
        pixelBufferPool = nil
        flight = TunnelFlight()
        renderer.resetCamera()
        lastFrameTime = nil
        longestFrameInterval = 0
        framesEnqueued = 0
        skippedFrames = 0
    }

    @objc private func renderFrame(_ link: CADisplayLink) {
        let frameTime = link.targetTimestamp
        flight.advance(to: frameTime, speed: settings.speed, branchFrequency: settings.branchFrequency,
                       allowsGrandHalls: settings.palette.wallMaterial != .light)
        let size = convertToBacking(bounds).size
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        guard width > 0, height > 0 else { return }
        guard gpuFramesInFlight < 2,
              let pool = bufferPool(width: width, height: height),
              let pixelBuffer = nextPixelBuffer(from: pool),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else {
            skippedFrames += 1
            return
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.colorFormat, width: width, height: height, mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0),
              let commandBuffer = renderer.encodeFrame(into: texture, flight: flight, settings: settings) else {
            skippedFrames += 1
            return
        }

        // Queue the frame one refresh ahead to give the video compositor time to present it.
        let interval = 1.0 / Double(targetFrameRate)
        let presentationTime = frameTime - hostStartTime + interval
        let sample = CMReadySampleBuffer(
            pixelBuffer: CVReadOnlyPixelBuffer(unsafeBuffer: pixelBuffer),
            presentationTimeStamp: CMTime(seconds: presentationTime, preferredTimescale: 600_000),
            duration: CMTime(seconds: interval, preferredTimescale: 600_000)
        )
        let currentRun = runID
        gpuFramesInFlight += 1
        commandBuffer.addCompletedHandler { [weak self] buffer in
            let completed = buffer.status == .completed
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.gpuFramesInFlight -= 1
                guard self.runID == currentRun else { return }
                guard completed else {
                    self.skippedFrames += 1
                    return
                }
                self.enqueue(sample, frameTime: frameTime)
            }
        }
        commandBuffer.commit()
    }

    private func enqueue(_ sample: CMReadySampleBuffer<CVReadOnlyPixelBuffer>, frameTime: CFTimeInterval) {
        let result = videoReceiver.enqueueImmediately(CMReadySampleBuffer<CMSampleBuffer.DynamicContent>(sample))
        switch result {
        case .enqueued, .enqueuedWithDecodeFailures:
            if let lastFrameTime {
                longestFrameInterval = max(longestFrameInterval, frameTime - lastFrameTime)
            }
            lastFrameTime = frameTime
            framesEnqueued += 1
            if framesEnqueued == 300 { logPerformance() }
        case .cancelledDueToFlushRequiredToResume:
            skippedFrames += 1
            videoReceiver.flush()
        case .cancelledDueToFlush, .cancelledDueToError:
            skippedFrames += 1
        @unknown default:
            skippedFrames += 1
        }
    }

    private func bufferPool(width: Int, height: Int) -> CVPixelBufferPool? {
        if let pixelBufferPool, pixelWidth == width, pixelHeight == height {
            return pixelBufferPool
        }
        let attributes: [String: Any] = [
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        var pool: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess else {
            return nil
        }
        pixelWidth = width
        pixelHeight = height
        pixelBufferPool = pool
        return pool
    }

    private func nextPixelBuffer(from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        let limit = [kCVPixelBufferPoolAllocationThresholdKey as String: 7] as CFDictionary
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
            kCFAllocatorDefault, pool, limit, &pixelBuffer
        ) == kCVReturnSuccess, let pixelBuffer else { return nil }
        if let colorSpace = Self.colorSpace {
            CVBufferSetAttachment(pixelBuffer, kCVImageBufferCGColorSpaceKey, colorSpace, .shouldPropagate)
        }
        return pixelBuffer
    }

    private func logPerformance() {
        let frames = framesEnqueued
        let skipped = skippedFrames
        let interval = longestFrameInterval * 1_000
        let logger = logger
        videoLayer.sampleBufferRenderer.loadVideoPerformanceMetrics { metrics in
            let displayed = metrics.map { $0.totalNumberOfFrames - $0.numberOfDroppedFrames } ?? 0
            let dropped = metrics?.numberOfDroppedFrames ?? 0
            logger.info("Video timing: \(frames) enqueued, \(displayed) displayed, \(dropped) dropped by compositor, \(skipped) skipped before queue, longest frame interval \(interval) ms")
        }
    }
}
