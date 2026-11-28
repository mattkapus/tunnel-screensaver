import Foundation

enum TunnelPalette: String, CaseIterable, Identifiable {
    case cosmic, aurora, ember, moonlight, dirt, stone, dirtAndStone

    var id: Self { self }

    var title: String {
        switch self {
        case .cosmic: "Cosmic"
        case .aurora: "Aurora"
        case .ember: "Ember"
        case .moonlight: "Moonlight"
        case .dirt: "Dirt"
        case .stone: "Stone"
        case .dirtAndStone: "Dirt & Stone"
        }
    }

    // Raw values match WallMaterial in Tunnel.metal.
    enum WallMaterial: UInt32 {
        case light, dirt, stone, dirtAndStone
    }

    var wallMaterial: WallMaterial {
        switch self {
        case .dirt: .dirt
        case .stone: .stone
        case .dirtAndStone: .dirtAndStone
        default: .light
        }
    }

    // These linear RGB colors are read directly by the Metal shaders.
    struct Tone {
        static let empty = Tone(haze: .zero, light: .zero, highlight: .zero, speck: .zero)

        var haze: SIMD3<Float>
        var light: SIMD3<Float>
        var highlight: SIMD3<Float>
        var speck: SIMD3<Float>
    }

    struct Colors {
        var first: Tone
        var second: Tone
        var night: SIMD3<Float>
        var glow: Float
        var rockFirst: Tone = .empty
        var rockSecond: Tone = .empty
    }

    func colors(glow: Float) -> Colors {
        switch self {
        case .cosmic:
            return Colors(
                first: Tone(haze: [0.021, 0.115, 0.38], light: [0.035, 0.52, 1],
                            highlight: [0.30, 0.79, 1], speck: [0.18, 0.48, 1]),
                second: Tone(haze: [0.22, 0.025, 0.43], light: [0.40, 0.13, 1],
                             highlight: [0.67, 0.38, 1], speck: [0.57, 0.26, 1]),
                night: [0.003, 0.005, 0.020], glow: glow
            )
        case .aurora:
            return Colors(
                first: Tone(haze: [0.010, 0.21, 0.22], light: [0.035, 0.74, 0.76],
                            highlight: [0.34, 0.96, 0.92], speck: [0.16, 0.73, 0.78]),
                second: Tone(haze: [0.025, 0.29, 0.10], light: [0.11, 0.90, 0.28],
                             highlight: [0.53, 1, 0.50], speck: [0.24, 0.79, 0.39]),
                night: [0.002, 0.012, 0.014], glow: glow
            )
        case .ember:
            return Colors(
                first: Tone(haze: [0.34, 0.13, 0.025], light: [1, 0.51, 0.06],
                            highlight: [1, 0.83, 0.35], speck: [1, 0.63, 0.18]),
                second: Tone(haze: [0.36, 0.031, 0.059], light: [1, 0.13, 0.18],
                             highlight: [1, 0.47, 0.38], speck: [1, 0.35, 0.25]),
                night: [0.019, 0.005, 0.008], glow: glow
            )
        case .moonlight:
            return Colors(
                first: Tone(haze: [0.036, 0.13, 0.26], light: [0.15, 0.46, 0.80],
                            highlight: [0.54, 0.75, 0.98], speck: [0.40, 0.67, 1]),
                second: Tone(haze: [0.19, 0.22, 0.31], light: [0.50, 0.60, 0.81],
                             highlight: [0.84, 0.91, 1], speck: [0.73, 0.84, 1]),
                night: [0.006, 0.010, 0.023], glow: glow
            )
        case .dirt:
            return Colors(
                first: Tone(haze: [0.067, 0.032, 0.014], light: [0.19, 0.093, 0.036],
                            highlight: [0.29, 0.19, 0.107], speck: [0.48, 0.34, 0.20]),
                second: Tone(haze: [0.13, 0.055, 0.020], light: [0.28, 0.155, 0.071],
                             highlight: [0.40, 0.26, 0.13], speck: [0.62, 0.51, 0.34]),
                night: [0.010, 0.005, 0.0025], glow: glow
            )
        case .stone:
            return Colors(
                first: Tone(haze: [0.052, 0.061, 0.066], light: [0.21, 0.23, 0.24],
                            highlight: [0.31, 0.34, 0.35], speck: [0.43, 0.51, 0.58]),
                second: Tone(haze: [0.105, 0.092, 0.071], light: [0.35, 0.32, 0.27],
                             highlight: [0.43, 0.40, 0.34], speck: [0.59, 0.58, 0.52]),
                night: [0.005, 0.007, 0.010], glow: glow
            )
        case .dirtAndStone:
            var colors = TunnelPalette.dirt.colors(glow: glow)
            let rock = TunnelPalette.stone.colors(glow: glow)
            colors.rockFirst = rock.first
            colors.rockSecond = rock.second
            colors.night = (colors.night + rock.night) * 0.5
            return colors
        }
    }
}

enum TunnelSpecks: Int, CaseIterable {
    case off = 0
    case sparse = 2
    case standard = 4
    case dense = 8

    var title: String {
        switch self {
        case .off: "Off"
        case .sparse: "Sparse"
        case .standard: "Standard"
        case .dense: "Dense"
        }
    }
}

struct TunnelSettings: Equatable {
    static let speedRange = 0.5...5.0
    static let glowRange = 0.4...1.6
    static let wallTransparencyRange = 0.0...0.9
    static let cameraMotionRange = 0.0...1.0
    static let detailAmountRange = 0.0...1.0
    static let defaultCameraMotion = 0.6
    static let defaultDetailAmount = 0.5
    static let defaultBranchFrequency = 0.45
    static let original = TunnelSettings()

    var speed = 1.0
    var palette = TunnelPalette.cosmic
    var specks = TunnelSpecks.standard
    var glow = 1.0
    private var cosmicWallTransparency = 0.0
    var wallTransparency = 0.0 {
        didSet {
            if palette == .cosmic {
                cosmicWallTransparency = wallTransparency
            }
        }
    }
    var cameraMotion = TunnelSettings.defaultCameraMotion
    var branchFrequency = TunnelSettings.defaultBranchFrequency
    var rootAmount = TunnelSettings.defaultDetailAmount
    var goldAmount = TunnelSettings.defaultDetailAmount
    var silverAmount = TunnelSettings.defaultDetailAmount
    var gemstoneAmount = TunnelSettings.defaultDetailAmount

    init() {}

    init(preferences: [String: Any]) {
        speed = Self.bounded(preferences["speed"] as? Double, within: Self.speedRange)
        glow = Self.bounded(preferences["glow"] as? Double, within: Self.glowRange)
        wallTransparency = Self.bounded(
            preferences["wallTransparency"] as? Double, within: Self.wallTransparencyRange, fallback: 0
        )
        cameraMotion = Self.bounded(
            preferences["cameraMotion"] as? Double, within: Self.cameraMotionRange, fallback: Self.defaultCameraMotion
        )
        branchFrequency = Self.bounded(
            preferences["branchFrequency"] as? Double, within: Self.detailAmountRange, fallback: Self.defaultBranchFrequency
        )
        rootAmount = Self.detailAmount(preferences["rootAmount"])
        goldAmount = Self.detailAmount(preferences["goldAmount"])
        silverAmount = Self.detailAmount(preferences["silverAmount"])
        gemstoneAmount = Self.detailAmount(preferences["gemstoneAmount"])
        if let value = preferences["palette"] as? String, let palette = TunnelPalette(rawValue: value) {
            self.palette = palette
        }
        if palette == .cosmic {
            cosmicWallTransparency = wallTransparency
        } else {
            // Older builds shared the value across the light-based styles.
            let fallback = palette.wallMaterial == .light ? wallTransparency : Self.wallTransparencyRange.lowerBound
            cosmicWallTransparency = Self.bounded(
                preferences["cosmicWallTransparency"] as? Double, within: Self.wallTransparencyRange, fallback: fallback
            )
        }
        if let value = preferences["specks"] as? Int, let specks = TunnelSpecks(rawValue: value) {
            self.specks = specks
        }
    }

    var preferences: [String: Any] {
        ["speed": speed, "palette": palette.rawValue, "specks": specks.rawValue,
         "glow": glow, "wallTransparency": wallTransparency, "cosmicWallTransparency": cosmicWallTransparency,
         "cameraMotion": cameraMotion,
         "branchFrequency": branchFrequency,
         "rootAmount": rootAmount, "goldAmount": goldAmount, "silverAmount": silverAmount,
         "gemstoneAmount": gemstoneAmount]
    }

    mutating func selectPalette(_ palette: TunnelPalette) {
        guard palette != self.palette else { return }
        self.palette = palette
        switch palette {
        case .cosmic:
            wallTransparency = cosmicWallTransparency
        case .dirt, .stone, .dirtAndStone:
            wallTransparency = Self.wallTransparencyRange.lowerBound
        default:
            break
        }
    }

    private static func detailAmount(_ value: Any?) -> Double {
        bounded(value as? Double, within: detailAmountRange, fallback: defaultDetailAmount)
    }

    private static func bounded(_ value: Double?, within range: ClosedRange<Double>, fallback: Double = 1) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

struct TunnelFlight {
    static let cruiseSpeed = 12.5
    // Matches the shader's block length and keeps fractional positions precise on long runs.
    private static let blockLength = 512.0
    private static let junctionSpacing = 128.0
    // Commit the route before the shader's farthest 66-unit lookahead reaches it.
    private static let junctionLookAhead = 68.0
    private static let hallInterval = 40.0 * junctionSpacing
    private static let hallLength = 768.0
    private static let hallLookAhead = 1100.0

    private struct Hall {
        let start: Double
        let seed: UInt32
        let early: Bool

        func pace(at distance: Double) -> Double {
            // These stations match the approach and exit of the stretched chamber in Metal.
            let along = (distance - start) / 1.5
            let slow = Self.ease(along, from: 26, to: 126) * (1 - Self.ease(along, from: 380, to: 474))
            return 1 - 0.43 * slow
        }

        private static func ease(_ value: Double, from start: Double, to end: Double) -> Double {
            let t = min(1, max(0, (value - start) / (end - start)))
            return t * t * t * (t * (6 * t - 15) + 10)
        }
    }

    let seed: SIMD2<UInt32>
    private(set) var turnLoad = 1.0
    private(set) var lastTime: TimeInterval?
    private var distance = 0.0
    private var requestedBranchFrequency = Float(TunnelSettings.defaultBranchFrequency)
    private var committedJunctions: [Int64: Float] = [:]
    private var requestedHall: Hall?
    private var hallRequestNumber: UInt32 = 0
    private var nextNaturalHallMinimum = 0.0

    init(seed: UInt64 = .random(in: UInt64.min...UInt64.max)) {
        self.seed = SIMD2(UInt32(truncatingIfNeeded: seed), UInt32(truncatingIfNeeded: seed >> 32))
    }

    var block: UInt32 {
        UInt32(truncatingIfNeeded: UInt64(distance / Self.blockLength))
    }

    var blockOffset: Float {
        Float(distance.truncatingRemainder(dividingBy: Self.blockLength))
    }

    private func hallSeed(_ key: UInt32) -> UInt32 {
        var key = key ^ seed.x ^ (seed.y &* 0x85ebca6b)
        key = (key ^ (key >> 16)) &* 0x7feb352d
        key = (key ^ (key >> 15)) &* 0x846ca68b
        return key ^ (key >> 16)
    }

    private func naturalHall(in interval: UInt64) -> Hall {
        let key = hallSeed(UInt32(truncatingIfNeeded: interval) &* 0x9e3779b9)
        let start = Double(interval) * Self.hallInterval + Double(18 + key % 9) * Self.junctionSpacing
        return Hall(start: start, seed: key | 1, early: false)
    }

    private func hall(near distance: Double) -> Hall? {
        func inRange(_ hall: Hall) -> Bool {
            distance >= hall.start - Self.hallLookAhead && distance < hall.start + Self.hallLength + Self.hallLookAhead
        }
        if let requestedHall, inRange(requestedHall) { return requestedHall }
        let interval = UInt64(distance / Self.hallInterval)
        // A long hall can still affect the route just beyond the end of its scheduling interval.
        let first = interval > 0 ? interval - 1 : 0
        for candidate in first...interval {
            let hall = naturalHall(in: candidate)
            if hall.start >= nextNaturalHallMinimum && inRange(hall) { return hall }
        }
        return nil
    }

    var grandHall: (start: Float, seed: UInt32, early: Bool) {
        guard let hall = hall(near: distance) else { return (0, 0, false) }
        let blockStart = distance - distance.truncatingRemainder(dividingBy: Self.blockLength)
        return (Float(hall.start - blockStart), hall.seed, hall.early)
    }

    mutating func requestGrandHall() {
        // Plan beyond the currently visible junctions. A second press leaves an active approach in place.
        let start = ceil((distance + 384) / Self.junctionSpacing) * Self.junctionSpacing
        if let hall = hall(near: distance), distance < hall.start + Self.hallLength + 320,
           hall.early || hall.start <= start + Self.junctionSpacing {
            return
        }
        hallRequestNumber &+= 1
        let key = hallSeed(0x9cd2e8f1 &+ hallRequestNumber &* 0x85ebca6b)
        requestedHall = Hall(start: start, seed: key | 1, early: true)
        nextNaturalHallMinimum = start + Self.hallLength + 1700
    }

    var branchFrequencies: (past: SIMD4<Float>, ahead: SIMD4<Float>) {
        let cell = Int64(distance / Self.junctionSpacing)
        return (
            SIMD4(
                committedJunctions[cell - 4] ?? requestedBranchFrequency,
                committedJunctions[cell - 3] ?? requestedBranchFrequency,
                committedJunctions[cell - 2] ?? requestedBranchFrequency,
                committedJunctions[cell - 1] ?? requestedBranchFrequency
            ),
            SIMD4(
                committedJunctions[cell] ?? requestedBranchFrequency,
                committedJunctions[cell + 1] ?? requestedBranchFrequency,
                requestedBranchFrequency,
                requestedBranchFrequency
            )
        )
    }

    mutating func advance(
        to time: TimeInterval, speed: Double, branchFrequency: Double = TunnelSettings.defaultBranchFrequency,
        allowsGrandHalls: Bool = false
    ) {
        if let lastTime {
            guard time > lastTime else { return }
            let elapsed = time - lastTime
            let travel = elapsed * Self.cruiseSpeed * speed
            let hall = allowsGrandHalls ? hall(near: distance) : nil
            let initialPace = hall?.pace(at: distance) ?? 1
            let pace = hall?.pace(at: distance + 0.5 * travel * initialPace) ?? 1
            distance += travel * pace
            // In a given curve, lateral acceleration scales with the square of speed.
            // Ease into the new load when the speed slider moves.
            let paceSpeed = speed * pace
            let targetLoad = paceSpeed * paceSpeed
            turnLoad += (targetLoad - turnLoad) * (1 - exp(-elapsed / 0.4))
        } else {
            turnLoad = speed * speed
        }
        lastTime = time
        requestedBranchFrequency = Float(branchFrequency)
        let current = Int64(distance / Self.junctionSpacing)
        let ahead = Int64((distance + Self.junctionLookAhead) / Self.junctionSpacing)
        if committedJunctions[ahead] == nil {
            committedJunctions = committedJunctions.filter { $0.key >= current - 4 }
            for cell in (current - 4)...ahead where committedJunctions[cell] == nil {
                committedJunctions[cell] = requestedBranchFrequency
            }
        }
    }
}
