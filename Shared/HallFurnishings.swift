import simd

struct HallFurnishings {
    private typealias Point = SIMD3<Float>

    enum Material: UInt32 {
        case stone, darkStone, oak, brass, bronze, water, jet
    }

    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var material: UInt32
    }

    let vertices: [Vertex]
    let ranges: [Range<Int>]

    init() {
        let meshes = [Self.chest(), Self.fountain(), Self.statue(), Self.coffin()]
        var vertices: [Vertex] = []
        var ranges: [Range<Int>] = []
        for mesh in meshes {
            let start = vertices.count
            vertices.append(contentsOf: mesh.vertices)
            ranges.append(start..<vertices.count)
        }
        self.vertices = vertices
        self.ranges = ranges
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
                            aspect: Float = 1, sides: Int = 24, _ material: Material) {
            var previous: [Point] = []
            for (height, radius) in profile {
                let ring = (0..<sides).map { i in
                    let angle = 2 * Float.pi * Float(i) / Float(sides)
                    return center + Point(radius * cos(angle), height, radius * aspect * sin(angle))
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
    }

    private static func chest() -> Mesh {
        var mesh = Mesh()
        mesh.box([0, 1.74, 0], [9.6, 3.0, 5.8], .oak)
        let steps = 12
        func lid(_ x: Float, _ i: Int, raised: Float = 0) -> Point {
            let angle = Float.pi * Float(i) / Float(steps)
            return [x, 3.24 + (2.40 + raised) * sin(angle), (2.92 + raised) * cos(angle)]
        }
        for i in 0..<steps {
            mesh.quad(lid(-4.83, i), lid(4.83, i), lid(4.83, i + 1), lid(-4.83, i + 1), .oak)
            mesh.triangle([-4.83, 3.24, 0], lid(-4.83, i + 1), lid(-4.83, i), .oak)
            mesh.triangle([4.83, 3.24, 0], lid(4.83, i), lid(4.83, i + 1), .oak)
        }
        for x: Float in [-4.15, 0, 4.15] {
            for i in 0..<steps {
                mesh.quad(lid(x - 0.24, i, raised: 0.11), lid(x + 0.24, i, raised: 0.11),
                          lid(x + 0.24, i + 1, raised: 0.11), lid(x - 0.24, i + 1, raised: 0.11), .brass)
            }
            mesh.box([x, 1.76, -2.94], [0.47, 3.03, 0.22], .brass)
            mesh.box([x, 1.76, 2.94], [0.47, 3.03, 0.22], .brass)
        }
        for y: Float in [0.52, 3.18] {
            mesh.box([0, y, -2.97], [9.70, 0.26, 0.18], .brass)
            mesh.box([0, y, 2.97], [9.70, 0.26, 0.18], .brass)
        }
        mesh.box([0, 2.76, -3.19], [1.36, 1.15, 0.32], .brass)
        mesh.box([0, 2.70, -3.37], [0.30, 0.40, 0.09], .darkStone)
        for x: Float in [-4.0, 4.0] {
            for z: Float in [-2.30, 2.30] {
                mesh.box([x, 0.21, z], [1.25, 0.44, 1.05], .darkStone)
            }
        }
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
        mesh.box([0, 1.22, 0], [6.1, 0.83, 5.6], .stone)
        mesh.box([0, 2.37, 0], [4.8, 1.49, 4.3], .darkStone)
        mesh.box([0, 3.19, 0], [5.35, 0.34, 4.9], .stone)
        mesh.box([0, 2.39, -2.18], [2.6, 0.66, 0.10], .brass)
        mesh.lathe([(3.29, 1.98), (4.06, 1.81), (6.70, 1.64), (9.45, 1.08), (10.36, 1.30),
                    (12.21, 1.61), (12.75, 1.15), (13.05, 0.62), (13.41, 0.64)],
                   aspect: 0.71, sides: 14, .bronze)
        mesh.oval([0, 14.29, -0.14], [0.85, 1.06, 0.76], .bronze)
        mesh.oval([0, 14.19, -0.87], [0.24, 0.31, 0.23], .bronze)
        mesh.lathe([(15.08, 0.77), (15.25, 0.83), (15.54, 0.80), (15.54, 0)],
                   around: [0, 0, -0.12], sides: 12, .bronze)
        mesh.oval([-1.50, 11.68, -0.10], [0.66, 0.94, 0.62], .bronze)
        mesh.arm([[-1.59, 11.58, -0.12], [-2.13, 10.08, -0.30], [-1.44, 9.72, -1.06]], radius: 0.41, .bronze)
        mesh.oval([-1.41, 9.75, -1.16], [0.39, 0.42, 0.38], .bronze)
        mesh.oval([1.50, 11.68, -0.10], [0.66, 0.94, 0.62], .bronze)
        mesh.arm([[1.62, 11.60, -0.14], [2.06, 10.16, -0.27], [2.68, 11.08, -1.13]], radius: 0.39, .bronze)
        mesh.oval([2.68, 11.07, -1.14], [0.38, 0.42, 0.37], .bronze)
        mesh.lathe([(3.31, 0.18), (14.16, 0.18)], around: [2.69, 0, -1.19], sides: 10, .brass)
        mesh.oval([2.69, 14.62, -1.19], [0.59, 0.62, 0.59], .bronze)
        return mesh
    }

    private static func coffin() -> Mesh {
        var mesh = Mesh()
        mesh.box([0, 0.33, 0], [7.65, 0.66, 12.8], .darkStone)
        mesh.box([0, 0.76, 0], [6.72, 0.36, 11.72], .stone)
        let outline: [SIMD2<Float>] = [[-1.90, -5.18], [1.90, -5.18], [2.82, -3.26], [2.0, 4.55],
                                      [1.48, 5.14], [-1.48, 5.14], [-2.0, 4.55], [-2.82, -3.26]]
        func edge(_ y: Float, _ scale: Float) -> [Point] {
            outline.map { [$0.x * scale, y, $0.y * scale] }
        }
        mesh.join(edge(0.94, 0.88), edge(2.66, 1.0), .stone)
        mesh.join(edge(2.66, 1.0), edge(2.83, 1.035), .darkStone)
        mesh.join(edge(2.83, 1.035), edge(3.18, 1.04), .stone)
        let lid = edge(3.53, 0.92)
        mesh.join(edge(3.18, 1.04), lid, .stone)
        for i in lid.indices {
            mesh.triangle([0, 3.53, 0], lid[(i + 1) % lid.count], lid[i], .darkStone)
        }
        mesh.box([0, 3.58, 0], [0.36, 0.11, 7.82], .brass)
        mesh.box([0, 3.59, -2.29], [3.09, 0.12, 0.40], .brass)
        mesh.oval([0, 3.67, -2.29], [0.62, 0.15, 0.62], .brass)
        return mesh
    }
}
