import Foundation

public struct LoomGlassWaveRandom {
    private var state: UInt64

    public init(seed: Int? = nil) {
        let start = seed.map { UInt64(bitPattern: Int64($0)) &* 0x9E37_79B9_7F4A_7C15 } ?? UInt64.random(in: 1 ... .max)
        state = start == 0 ? 0x9E37_79B9_7F4A_7C15 : start
    }

    public mutating func next() -> Double {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return Double((state &* 0x2545_F491_4F6C_DD1D) >> 11) / 9_007_199_254_740_992
    }
}

public struct LoomGlassWaveSpec: Equatable {
    public static let shadowBlur = 6.0
    public static let shadowDrop = 2.0
    public static let rimWidth = 1.0

    public var rest: CGFloat = 35
    public var maxLevel: CGFloat = 1.5
    public var crests = 3
    public var amplitude: CGFloat = 20
    public var travel: CGFloat = 16
    public var colors: [Value] = []
    public var flat = false
    public var animated = true
    public var seed: Int?
    public var disc: CGFloat?

    public init(_ value: Value = .null) {
        guard case let .record(r) = value else { return }
        func number(_ key: String, _ fallback: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
            guard let v = r[key]?.asDouble, v.isFinite else { return fallback }
            return min(range.upperBound, max(range.lowerBound, CGFloat(v)))
        }
        rest = number("rest", 35, 1 ... 1024)
        maxLevel = number("max", 1.5, 0.001 ... 1_000_000)
        crests = Int(number("crests", 3, 1 ... 3))
        amplitude = number("amplitude", 20, 0.01 ... 1024)
        travel = number("travel", 16, 0 ... 1024)
        colors = r["colors"]?.asList ?? []
        flat = r["flat"]?.isTruthy ?? false
        animated = r["animated"].map { $0 == .null || $0.isTruthy } ?? true
        seed = r["seed"]?.asInt
        if let v = r["disc"]?.asDouble, v.isFinite, v > 0 { disc = min(1024, CGFloat(v)) }
    }

    public var overflow: CGFloat {
        let motions = LoomGlassWaveMotion.all.suffix(crests)
        let randomness = motions.map(\.maxRandomness).max() ?? 0, offset = motions.map(\.maxOffset).max() ?? 0
        let deepest = amplitude * randomness * 0.25 * 1.3 + travel * offset
        return ceil(deepest + CGFloat(Self.shadowDrop + 3 * Self.shadowBlur + Self.rimWidth * 0.5))
    }

    public var height: CGFloat { disc.map(LoomGlassDiscModel.side) ?? rest + overflow }

    public func edgeInset(width: CGFloat) -> CGFloat {
        width > 0 ? min(min(rest, width) / 2 / width, 0.25) : 0
    }
}

struct LoomGlassWaveMotion {
    let minRandomness, maxRandomness, minSpeed, maxSpeed, minOffset, maxOffset: CGFloat

    static let all = [
        LoomGlassWaveMotion(minRandomness: 1.2, maxRandomness: 1.7, minSpeed: 1, maxSpeed: 5.8, minOffset: 0.1, maxOffset: 1),
        LoomGlassWaveMotion(minRandomness: 1.2, maxRandomness: 1.5, minSpeed: 1, maxSpeed: 4.4, minOffset: 0.1, maxOffset: 0.55),
        LoomGlassWaveMotion(minRandomness: 1, maxRandomness: 1.3, minSpeed: 0.9, maxSpeed: 3.2, minOffset: 0, maxOffset: 0),
    ]
}

public struct LoomGlassWaveModel {
    public static let pointCount = 6
    static let levelSmoothing: CGFloat = 0.93
    static let speedMultiplier: CGFloat = 0.85

    private struct Crest {
        let motion: LoomGlassWaveMotion
        var from: [CGPoint] = []
        var to: [CGPoint] = []
        var elapsed: CGFloat = 0
        var duration: CGFloat = 1
        var speedLevel: CGFloat = 0

        mutating func next(_ random: inout LoomGlassWaveRandom) {
            to = points(&random)
            let speed = (motion.minSpeed + (motion.maxSpeed - motion.minSpeed) * speedLevel) * LoomGlassWaveModel.speedMultiplier
            duration = 1 / max(speed, 0.05)
            speedLevel = 0
        }

        func points(_ random: inout LoomGlassWaveRandom) -> [CGPoint] {
            let randomness = motion.minRandomness + (motion.maxRandomness - motion.minRandomness) * speedLevel
            let count = LoomGlassWaveModel.pointCount
            let segment = 1 / CGFloat(count - 1), rangeStart = 1 / (1 + randomness / 10)
            return (0 ..< count).map { i in
                if i == 0 { return CGPoint(x: 0, y: 0) }
                if i == count - 1 { return CGPoint(x: 1, y: 0) }
                let offset = (rangeStart + CGFloat(random.next()) * (1 - rangeStart)) / 2
                return CGPoint(x: segment * CGFloat(i) + segment - segment * offset, y: (randomness * CGFloat(random.next()) - randomness * 0.5) * offset)
            }
        }
    }

    private var random: LoomGlassWaveRandom
    private var crests: [Crest]
    public private(set) var target: CGFloat = 0
    public private(set) var level: CGFloat = 0

    public init(crests: Int = 3, seed: Int? = nil) {
        var random = LoomGlassWaveRandom(seed: seed)
        self.crests = LoomGlassWaveMotion.all.suffix(crests).map { motion in
            var crest = Crest(motion: motion)
            crest.from = crest.points(&random)
            crest.next(&random)
            return crest
        }
        self.random = random
    }

    public mutating func setLevel(_ value: CGFloat) {
        target = min(1, max(value.isFinite ? value : 0, 0))
        for i in crests.indices { crests[i].speedLevel = max(crests[i].speedLevel, target) }
    }

    public mutating func advance(by seconds: CGFloat) {
        let smoothing = pow(Self.levelSmoothing, seconds * 60)
        level = level * smoothing + target * (1 - smoothing)
        for i in crests.indices {
            crests[i].elapsed += seconds
            while crests[i].elapsed >= crests[i].duration {
                crests[i].elapsed -= crests[i].duration
                crests[i].from = crests[i].to
                crests[i].next(&random)
            }
        }
    }

    public static func ease(_ x: CGFloat) -> CGFloat {
        func curve(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { (((1 - 3 * b + 3 * a) * t + (3 * b - 6 * a)) * t + 3 * a) * t }
        func slope(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { 3 * (1 - 3 * b + 3 * a) * t * t + 2 * (3 * b - 6 * a) * t + 3 * a }
        var t = x
        for _ in 0 ..< 4 {
            let s = slope(t, 0.42, 0.58)
            if s == 0 { break }
            t -= (curve(t, 0.42, 0.58) - x) / s
        }
        let value = curve(t, 0, 1)
        return value >= 0.997 ? 1 : value
    }

    public func parameters(width: CGFloat, spec: LoomGlassWaveSpec) -> [Float] {
        let inset = spec.edgeInset(width: width), last = Self.pointCount - 1
        var out: [Float] = []
        out.reserveCapacity(3 * (Self.pointCount * 4 + 2) + 4)
        for index in 0 ..< 3 {
            let crest = index - (3 - crests.count)
            guard !spec.flat, crest >= 0 else {
                for _ in 0 ..< 2 { for i in 0 ... last { out += [i == last ? 1 : Float(i) / Float(last), 0] } }
                out += [0, 0]
                continue
            }
            let c = crests[crest], m = c.motion
            let lift = (m.minOffset > 0 ? (m.minOffset + (m.maxOffset - m.minOffset) * level) * spec.travel : 0) / spec.amplitude
            for points in [c.from, c.to] {
                for (i, p) in points.enumerated() { out += [Float(inset + p.x * (1 - inset * 2)), Float(i == 0 || i == last ? p.y : p.y + lift)] }
            }
            out += [Float(Self.ease(max(0, min(1, c.elapsed / c.duration)))), 0]
        }
        return out + [Float(width), Float(spec.rest), Float(spec.amplitude), 0.5]
    }
}
