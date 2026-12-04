import simd

struct HallFurnishings {
    private typealias Point = SIMD3<Float>

    // These raw values match the material cases in GrandHall.h.
    enum Material: UInt32 {
        case stone, darkStone, coinPile, brass, bronze, water, jet, gold, silver, ruby, emerald, sapphire
        case oak, marble, redStone
    }

    struct Centerpiece {
        let vertices: Range<Int>
        let radius: Float
    }

    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var material: UInt32
    }

    let vertices: [Vertex]
    private let centerpieces: [Centerpiece]

    init() {
        let meshes = [Self.treasurePile(), Self.fountain().scaled(by: 2.5),
                      Self.statue().scaled(by: 2.6), Self.mausoleum()]
        var vertices: [Vertex] = []
        var centerpieces: [Centerpiece] = []
        for mesh in meshes {
            let start = vertices.count
            vertices.append(contentsOf: mesh.vertices)
            let radius = mesh.vertices.reduce(Float(0)) { radius, vertex in
                max(radius, simd_length(SIMD2(vertex.position.x, vertex.position.z)))
            }
            centerpieces.append(Centerpiece(vertices: start..<vertices.count, radius: radius))
        }
        self.vertices = vertices
        self.centerpieces = centerpieces
    }

    func centerpiece(for seed: UInt32) -> Centerpiece {
        // The low bits control the direction of the flight and the hall's geometry.
        centerpieces[Int(seed >> 8) % centerpieces.count]
    }

    private struct Mesh {
        var vertices: [Vertex] = []

        mutating func triangle(_ a: Point, _ b: Point, _ c: Point, _ material: Material) {
            let area = simd_cross(b - a, c - a)
            guard simd_length_squared(area) > 1e-10 else { return }
            let normal = simd_normalize(area)
            for point in [a, b, c] {
                vertices.append(Vertex(position: point, normal: normal, material: material.rawValue))
            }
        }

        mutating func quad(_ a: Point, _ b: Point, _ c: Point, _ d: Point, _ material: Material) {
            triangle(a, b, c, material)
            triangle(a, c, d, material)
        }

        mutating func join(_ bottom: [Point], _ top: [Point], _ material: Material) {
            for i in bottom.indices {
                let next = (i + 1) % bottom.count
                quad(bottom[i], bottom[next], top[next], top[i], material)
            }
        }

        mutating func box(_ center: Point, _ size: Point, _ material: Material) {
            let half = size * 0.5
            let corners: [SIMD2<Float>] = [[-1, -1], [1, -1], [1, 1], [-1, 1]]
            let bottom = corners.map { center + Point($0.x * half.x, -half.y, $0.y * half.z) }
            let top = corners.map { center + Point($0.x * half.x, half.y, $0.y * half.z) }
            join(bottom, top, material)
            quad(top[0], top[3], top[2], top[1], material)
            quad(bottom[0], bottom[1], bottom[2], bottom[3], material)
        }

        mutating func lathe(_ profile: [(Float, Float)], around center: Point = .zero,
                            aspect: Float = 1, sides: Int = 24, axis: Point = [0, 1, 0],
                            _ material: Material) {
            let reference: Point = abs(axis.z) < 0.9 ? [0, 0, 1] : [0, 1, 0]
            let right = simd_normalize(simd_cross(axis, reference))
            let back = simd_cross(right, axis)
            var previous: [Point] = []
            for (height, radius) in profile {
                let ring = (0..<sides).map { i in
                    let angle = 2 * Float.pi * Float(i) / Float(sides)
                    return center + axis * height + right * (radius * cos(angle)) + back * (radius * aspect * sin(angle))
                }
                if !previous.isEmpty { join(previous, ring, material) }
                previous = ring
            }
        }

        mutating func arm(_ points: [Point], radius: Float, sides: Int = 8, _ material: Material) {
            var previous: [Point] = []
            for i in points.indices {
                let tangent = simd_normalize(points[min(points.count - 1, i + 1)] - points[max(0, i - 1)])
                let reference: Point = abs(tangent.y) > 0.9 ? [1, 0, 0] : [0, 1, 0]
                let right = simd_normalize(simd_cross(tangent, reference))
                let up = simd_cross(tangent, right)
                let ring = (0..<sides).map { side in
                    let angle = 2 * Float.pi * Float(side) / Float(sides)
                    return points[i] + radius * (cos(angle) * right + sin(angle) * up)
                }
                if !previous.isEmpty { join(previous, ring, material) }
                previous = ring
            }
        }

        mutating func oval(_ center: Point, _ radii: Point, _ material: Material) {
            let profile = (0...10).map { step in
                let angle = (Float(step) / 10 - 0.5) * Float.pi
                return (sin(angle) * radii.y, cos(angle) * radii.x)
            }
            lathe(profile, around: center, aspect: radii.z / radii.x, sides: 16, material)
        }

        mutating func coin(at center: Point, radius: Float, tilt: Point = [0, 1, 0], _ material: Material) {
            lathe([(-0.12, radius * 0.87), (0, radius), (0.14, radius),
                   (0.21, radius * 0.84), (0.21, 0)],
                  around: center, sides: 9, axis: tilt, material)
        }

        mutating func place(_ part: Mesh, at origin: Point, yaw: Float = 0, pitch: Float = 0, scale: Float = 1) {
            let orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
            vertices.append(contentsOf: part.vertices.map { vertex in
                Vertex(position: origin + orientation.act(vertex.position * scale),
                       normal: orientation.act(vertex.normal), material: vertex.material)
            })
        }

        func scaled(by scale: Float) -> Mesh {
            Mesh(vertices: vertices.map { Vertex(position: $0.position * scale, normal: $0.normal, material: $0.material) })
        }
    }

    private static func treasurePile() -> Mesh {
        var mesh = Mesh()
        let fullTurn = 2 * Float.pi
        func surface(_ t: Float, _ angle: Float) -> Point {
            let rim = 1 + 0.09 * sin(3 * angle) + 0.06 * cos(5 * angle + 0.7)
            let shoulder = 1 + 0.34 * t * sin(2 * angle + 0.4)
            let ripples = 2.3 * t * (1 - t) * sin(22 * t + 3 * angle)
            let height = 13.8 * pow(1 - t, 1.4) * shoulder + ripples
            return [20.0 * t * rim * cos(angle), height, 18.0 * t * rim * sin(angle)]
        }
        var inner: [Point] = []
        for step in 0...20 {
            let outer = (0..<64).map { surface(Float(step) / 20, fullTurn * Float($0) / 64) }
            if !inner.isEmpty { mesh.join(outer, inner, .coinPile) }
            inner = outer
        }

        // Fixed mesh details stay put as they pass from one tunnel block to the next.
        var seed: UInt32 = 0xa1c2906b
        func random() -> Float {
            seed = 1_664_525 &* seed &+ 1_013_904_223
            return Float(seed >> 8) / 16_777_216
        }
        for index in 0..<360 {
            let t = 0.98 * sqrt(random())
            let angle = fullTurn * random()
            let center = surface(t, angle)
            let tilt = simd_normalize(Point(0.56 * cos(angle) + random() - 0.5, 1, 0.62 * sin(angle) + random() - 0.5))
            let radius = 0.31 + 0.28 * random()
            let raised = 0.10 + 0.27 * random()
            let metal: Material = index.isMultiple(of: 6) ? .silver : .gold
            mesh.coin(at: center + Point(0, raised, 0), radius: radius, tilt: tilt, metal)
        }
        for material in [Material.ruby, .emerald, .sapphire] {
            for _ in 0..<7 {
                let center = surface(0.23 + 0.70 * sqrt(random()), fullTurn * random())
                let radius = 0.50 + 0.45 * random()
                mesh.lathe([(-0.35, 0.2 * radius), (0.28, radius), (0.48, radius),
                            (0.86, 0.5 * radius), (0.86, 0)],
                           around: center + Point(0, 0.28, 0), aspect: 0.79, sides: 6, material)
            }
        }

        mesh.place(chest(open: true), at: surface(0.57, -2.27) + Point(0, -0.70, 0),
                   yaw: 0.26, pitch: -0.34)
        mesh.place(chest(open: false), at: surface(0.39, -0.32) + Point(0, -0.65, 0),
                   yaw: -0.40, pitch: -0.09, scale: 0.87)
        mesh.place(goblet(.gold), at: surface(0.64, -1.20) + Point(0, -0.18, 0), pitch: 0.21)
        mesh.place(goblet(.silver), at: surface(0.79, -1.53) + Point(0, 0.85, 0),
                   yaw: 0.35, pitch: -1.34, scale: 0.78)

        var shield = Mesh()
        shield.lathe([(0, 2.65), (0.18, 2.65), (0.48, 2.38), (0.71, 1.30), (0.78, 0)], .bronze)
        shield.lathe([(0.16, 2.65), (0.32, 2.63), (0.43, 2.48), (0.41, 2.37)], .brass)
        shield.lathe([(0.77, 0.77), (0.94, 0.86), (1.20, 0.64), (1.39, 0.33), (1.43, 0)], .silver)
        mesh.place(shield, at: surface(0.69, -0.68) + Point(0, 0.61, 0), yaw: 0.42, pitch: -0.90)
        return mesh
    }

    private static func chest(open: Bool) -> Mesh {
        var mesh = Mesh()
        mesh.box([0, 0.23, 0], [7.5, 0.46, 4.6], .oak)
        for z: Float in [-2.18, 2.18] {
            mesh.box([0, 1.62, z], [7.5, 2.46, 0.30], .oak)
            for y: Float in [0.52, 2.76] {
                mesh.box([0, y, z], [7.67, 0.27, 0.51], .brass)
            }
            for x: Float in [-2.76, 2.76] {
                mesh.box([x, 1.64, z], [0.41, 2.47, 0.44], .brass)
            }
        }
        for x: Float in [-3.58, 3.58] {
            mesh.box([x, 1.60, 0], [0.35, 2.49, 4.39], .oak)
            mesh.box([x, 2.73, 0], [0.50, 0.28, 4.65], .brass)
        }
        mesh.box([0, 2.46, -2.42], [1.14, 0.92, 0.22], .brass)
        mesh.box([0, 2.42, -2.55], [0.22, 0.33, 0.06], .darkStone)

        let hinge: Float = 2.32
        let segments = 12
        func lidPoint(_ x: Float, _ step: Int, rim: Float = 0) -> Point {
            let angle = Float.pi * Float(step) / Float(segments)
            return [x, (1.76 + rim) * sin(angle), (hinge + rim) * cos(angle) - hinge]
        }
        var lid = Mesh()
        for step in 0..<segments {
            lid.quad(lidPoint(-3.8, step), lidPoint(3.8, step),
                     lidPoint(3.8, step + 1), lidPoint(-3.8, step + 1), .oak)
            for side: Float in [-1, 1] {
                let end = 3.8 * side
                lid.triangle([end, 0, -hinge], lidPoint(end, step), lidPoint(end, step + 1), .oak)
            }
            for x: Float in [-2.76, 2.76] {
                lid.quad(lidPoint(x - 0.22, step, rim: 0.13), lidPoint(x + 0.22, step, rim: 0.13),
                         lidPoint(x + 0.22, step + 1, rim: 0.13), lidPoint(x - 0.22, step + 1, rim: 0.13), .brass)
            }
        }
        lid.box([0, 0.01, -hinge], [7.4, 0.16, 4.58], .oak)
        lid.box([0, 0.08, -4.65], [7.67, 0.28, 0.29], .brass)
        mesh.place(lid, at: [0, 2.84, hinge], pitch: open ? 1.24 : 0)
        if open {
            mesh.lathe([(2.08, 2.92), (2.45, 2.82), (2.88, 1.95), (3.24, 0)],
                       aspect: 0.67, .coinPile)
            for index in 0..<17 {
                let angle = Float(index) * 2.39996
                let t = sqrt(Float(index) / 17)
                mesh.coin(at: [2.77 * t * cos(angle), 3.22 - 0.75 * t, 1.78 * t * sin(angle)],
                          radius: 0.29 + 0.1 * sin(angle), index.isMultiple(of: 5) ? .silver : .gold)
            }
        }
        return mesh
    }

    private static func goblet(_ metal: Material) -> Mesh {
        var mesh = Mesh()
        mesh.lathe([(0, 0.92), (0.18, 0.99), (0.34, 0.68), (0.49, 0.20),
                    (1.16, 0.18), (1.31, 0.39), (1.45, 0.57), (1.79, 0.91), (2.40, 1.00),
                    (2.86, 1.10), (2.94, 1.03), (2.90, 0.91), (2.49, 0.80), (1.94, 0.68), (1.73, 0)], metal)
        mesh.lathe([(2.79, 1.09), (2.87, 1.14), (2.98, 1.06), (2.95, 0.97)], .brass)
        mesh.lathe([(2.43, 1.01), (2.53, 1.06), (2.66, 1.05)], .bronze)
        return mesh
    }

    private static func fountain() -> Mesh {
        var mesh = Mesh()
        mesh.lathe([(0, 8.75), (0.38, 8.75), (0.62, 8.10), (1.38, 8.08), (1.65, 8.48),
                    (2.28, 8.48), (2.48, 8.23), (2.48, 7.33), (2.16, 7.13), (0.50, 6.48), (0.50, 0)], .stone)
        mesh.lathe([(1.78, 0), (1.78, 7.04)], sides: 40, .water)
        mesh.lathe([(1.60, 2.3), (2.35, 2.3), (2.58, 1.45), (5.88, 0.97), (6.18, 1.52),
                    (6.62, 2.8), (7.19, 2.91), (7.39, 2.70), (7.39, 0)], .darkStone)
        mesh.lathe([(7.41, 0), (7.41, 2.56)], .water)
        mesh.oval([0, 8.08, 0], [0.68, 0.84, 0.68], .brass)
        for i in 0..<6 {
            let angle = Float(i) * Float.pi / 3
            let points = (0...12).map { step -> Point in
                let t = Float(step) / 12
                let spread = 0.35 + 5.66 * t
                let height = 8.67 + 5.1 * t - 11.97 * t * t
                return [spread * cos(angle), height, spread * sin(angle)]
            }
            mesh.arm(points, radius: 0.155, sides: 6, .jet)
        }
        return mesh
    }

    private static func statue() -> Mesh {
        var mesh = Mesh()
        mesh.box([0, 0.40, 0], [7.6, 0.80, 6.9], .darkStone)
        mesh.box([0, 1.22, 0], [6.1, 0.83, 5.6], .marble)
        mesh.box([0, 2.37, 0], [4.8, 1.49, 4.3], .darkStone)
        mesh.box([0, 3.19, 0], [5.35, 0.34, 4.9], .marble)
        mesh.box([0, 2.39, -2.18], [2.6, 0.66, 0.10], .brass)
        mesh.lathe([(3.29, 1.98), (4.06, 1.81), (6.70, 1.64), (9.45, 1.08), (10.36, 1.30),
                    (12.21, 1.61), (12.75, 1.15), (13.05, 0.62), (13.41, 0.64)],
                   aspect: 0.71, sides: 14, .marble)
        mesh.oval([0, 14.29, -0.14], [0.85, 1.06, 0.76], .marble)
        mesh.oval([0, 14.19, -0.87], [0.24, 0.31, 0.23], .marble)
        mesh.lathe([(15.08, 0.77), (15.25, 0.83), (15.54, 0.80), (15.54, 0)],
                   around: [0, 0, -0.12], sides: 12, .marble)
        mesh.oval([-1.50, 11.68, -0.10], [0.66, 0.94, 0.62], .marble)
        mesh.arm([[-1.59, 11.58, -0.12], [-2.13, 10.08, -0.30], [-1.44, 9.72, -1.06]], radius: 0.41, .marble)
        mesh.oval([-1.41, 9.75, -1.16], [0.39, 0.42, 0.38], .marble)
        mesh.oval([1.50, 11.68, -0.10], [0.66, 0.94, 0.62], .marble)
        mesh.arm([[1.62, 11.60, -0.14], [2.06, 10.16, -0.27], [2.68, 11.08, -1.13]], radius: 0.39, .marble)
        mesh.oval([2.68, 11.07, -1.14], [0.38, 0.42, 0.37], .marble)
        mesh.lathe([(3.31, 0.18), (14.16, 0.18)], around: [2.69, 0, -1.19], sides: 10, .marble)
        mesh.oval([2.69, 14.62, -1.19], [0.59, 0.62, 0.59], .marble)
        return mesh
    }

    private static func mausoleum() -> Mesh {
        var mesh = Mesh()
        mesh.box([0, 0.45, 0], [28, 0.9, 26], .darkStone)
        mesh.box([0, 1.34, 0.4], [26, 0.9, 24], .stone)
        mesh.box([0, 2.23, 0.8], [24.5, 0.9, 22], .stone)
        mesh.box([0, 7.36, 2], [21, 9.4, 15.8], .stone)
        mesh.box([0, 12.27, 0.3], [23.6, 0.8, 20.4], .darkStone)
        mesh.box([0, 12.94, 0.3], [25.1, 0.55, 21.6], .stone)

        let eave: Float = 13.2
        let ridge: Float = 19.4
        let front: Float = -11.0
        let back: Float = 10.9
        for side: Float in [-1, 1] {
            let edge = side * 12.8
            mesh.quad([edge, eave, front], [edge, eave, back], [0, ridge, back], [0, ridge, front], .darkStone)
        }
        mesh.triangle([-12.8, eave, front], [12.8, eave, front], [0, ridge, front], .stone)
        mesh.triangle([12.8, eave, back], [-12.8, eave, back], [0, ridge, back], .stone)
        for z in [front, back] {
            for side: Float in [-1, 1] {
                mesh.arm([[side * 12.5, eave + 0.07, z], [0, ridge + 0.12, z]], radius: 0.28, sides: 4, .brass)
            }
        }
        let crest: Point = [0, 16.13, front - 0.05]
        mesh.lathe([(0, 2.70), (0.15, 2.70), (0.30, 2.43), (0.30, 0)],
                   around: crest, sides: 40, axis: [0, 0, -1], .stone)
        // Four flared arms form a cross pattée inlaid in the pediment's stone medallion.
        let cross = crest + Point(0, 0, -0.33)
        let neck: Float = 0.46
        mesh.quad(cross + [-neck, -neck, 0], cross + [-neck, neck, 0],
                  cross + [neck, neck, 0], cross + [neck, -neck, 0], .redStone)
        for direction: SIMD2<Float> in [[0, 1], [1, 0], [0, -1], [-1, 0]] {
            let length = Point(direction.x, direction.y, 0)
            let width = Point(-direction.y, direction.x, 0)
            mesh.quad(cross + length * neck + width * neck, cross + length * 2.04 + width * 0.99,
                      cross + length * 2.04 - width * 0.99, cross + length * neck - width * neck, .redStone)
        }

        for x: Float in [-9.0, -5.75, 5.75, 9.0] {
            mesh.box([x, 2.91, -8.0], [2.14, 0.51, 2.14], .darkStone)
            mesh.lathe([(3.14, 0.91), (3.4, 0.91), (3.73, 0.67), (4.08, 0.59),
                        (10.65, 0.49), (10.88, 0.70), (11.47, 0.88), (11.72, 0.88)],
                       around: [x, 0, -8.0], sides: 12, .stone)
            mesh.box([x, 11.74, -8.0], [2.12, 0.46, 2.12], .darkStone)
        }

        // Recessed metal doors under a stone arch, behind the columns of the porch.
        let doorZ: Float = -6.05
        let doorBase: Float = 2.7
        let spring: Float = 7.15
        let innerRadius: Float = 2.93
        let outerRadius: Float = 3.57
        mesh.box([0, (doorBase + spring) / 2, doorZ], [2 * innerRadius, spring - doorBase, 0.2], .bronze)
        for side: Float in [-1, 1] {
            mesh.box([side * (innerRadius + outerRadius) / 2, (doorBase + spring) / 2, doorZ - 0.09],
                     [outerRadius - innerRadius, spring - doorBase, 0.42], .darkStone)
        }
        for step in 0..<14 {
            let a = Float.pi * Float(step) / 14
            let b = Float.pi * Float(step + 1) / 14
            func rim(_ radius: Float, _ angle: Float, z: Float) -> Point {
                [radius * cos(angle), spring + radius * sin(angle), z]
            }
            mesh.triangle([0, spring, doorZ - 0.1], rim(innerRadius, b, z: doorZ - 0.1),
                          rim(innerRadius, a, z: doorZ - 0.1), .bronze)
            mesh.quad(rim(innerRadius, a, z: doorZ - 0.28), rim(innerRadius, b, z: doorZ - 0.28),
                      rim(outerRadius, b, z: doorZ - 0.28), rim(outerRadius, a, z: doorZ - 0.28),
                      step.isMultiple(of: 2) ? .stone : .darkStone)
        }
        mesh.box([0, 6.26, doorZ - 0.15], [0.13, 7.12, 0.14], .darkStone)
        for x: Float in [-0.63, 0.63] {
            mesh.oval([x, 5.73, doorZ - 0.17], [0.22, 0.32, 0.17], .brass)
        }
        for side: Float in [-1, 1] {
            mesh.box([side * 10.52, 7.2, 2], [0.32, 4.9, 8.3], .darkStone)
            mesh.box([side * 10.72, 7.2, 2], [0.15, 4.2, 7.6], .stone)
        }
        return mesh
    }
}
