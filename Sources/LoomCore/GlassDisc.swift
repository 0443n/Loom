import Foundation

public struct LoomGlassDiscModel {
    public static let pointCount = 8, sampleCount = 256
    static let centreScale: CGFloat = 0.45
    static let nearScale: CGFloat = 0.57 * 1.1
    static let farScale: CGFloat = 0.45 * (1 + CGFloat(5).squareRoot()) * (1 + CGFloat(5).squareRoot()) / 4
    static let levelSmoothing: CGFloat = 0.9
    static let restingPresence: CGFloat = 0.75
    static let presenceIn: CGFloat = 0.35, presenceOut: CGFloat = 0.15
    static let handle: CGFloat = {
        let angle = 2 * CGFloat.pi / CGFloat(pointCount)
        return 4 / 3 * tan(angle / 4) / sin(angle / 2) / 2
    }()

    private struct Ring {
        var from: [CGPoint]
        var to: [CGPoint]
        var elapsed: CGFloat = 0
        var duration: CGFloat = 1 / 0.9
        var peak: CGFloat = 0
    }

    private var random: LoomGlassWaveRandom
    private var rings: [Ring]
    private var presenceFrom = restingPresence, presenceElapsed: CGFloat = 0
    public private(set) var presence = restingPresence
    public private(set) var target: CGFloat = 0
    public private(set) var level: CGFloat = 0
    public private(set) var active = false
    public private(set) var settled = true

    public init(seed: Int? = nil) {
        var random = LoomGlassWaveRandom(seed: seed)
        rings = (0 ..< 2).map { _ in
            let from = Self.points(&random)
            return Ring(from: from, to: Self.points(&random))
        }
        self.random = random
    }

    public static func side(disc: CGFloat) -> CGFloat {
        let reach = disc / centreScale * farScale * 1.05
        return 2 * ceil(reach / 2 + CGFloat(LoomGlassWaveSpec.shadowDrop + 3 * LoomGlassWaveSpec.shadowBlur + LoomGlassWaveSpec.rimWidth * 0.5))
    }

    public mutating func setLevel(_ value: CGFloat) {
        target = min(1, max(value.isFinite ? value : 0, 0))
        for i in rings.indices { rings[i].peak = max(rings[i].peak, target) }
    }

    public mutating func setActive(_ value: Bool) {
        guard value != active else { return }
        active = value
        settled = false
        presenceFrom = presence
        presenceElapsed = 0
    }

    public mutating func advance(by seconds: CGFloat) {
        let smoothing = pow(Self.levelSmoothing, seconds * 60)
        level = level * smoothing + target * (1 - smoothing)
        for i in rings.indices {
            rings[i].elapsed += seconds
            while rings[i].elapsed >= rings[i].duration {
                rings[i].elapsed -= rings[i].duration
                rings[i].from = rings[i].to
                rings[i].to = Self.points(&random)
                rings[i].duration = 1 / (0.9 + 3.1 * rings[i].peak)
                rings[i].peak = 0
            }
        }
        let duration = active ? Self.presenceIn : Self.presenceOut, goal = active ? 1 : Self.restingPresence
        presenceElapsed = min(duration, presenceElapsed + seconds)
        presence = presenceFrom + (goal - presenceFrom) * LoomGlassWaveModel.ease(presenceElapsed / duration)
        settled = !active && presenceElapsed >= duration
    }

    private static func points(_ random: inout LoomGlassWaveRandom) -> [CGPoint] {
        let angle = 2 * CGFloat.pi / CGFloat(pointCount), jitter = angle * 0.1, least: CGFloat = 1 / 1.1
        let start = angle * CGFloat(random.next())
        return (0 ..< pointCount).map { i in
            let radius = (least + CGFloat(random.next()) * (1 - least)) / 2
            let step = angle + angle * (jitter * CGFloat(random.next()) - jitter * 0.5)
            let phase = start + CGFloat(i) * step
            return CGPoint(x: sin(phase) * radius, y: cos(phase) * radius)
        }
    }

    public func parameters(disc: CGFloat, flat: Bool) -> [Float] {
        let circle = (0 ..< Self.pointCount).map { i -> CGPoint in
            let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(Self.pointCount)
            return CGPoint(x: sin(angle) / 2, y: cos(angle) / 2)
        }
        let still = Ring(from: circle, to: circle)
        let outer = (Self.nearScale + (Self.farScale - Self.nearScale) * level) * presence
        let shapes = flat ? [(still, Self.centreScale), (still, Self.centreScale), (still, Self.centreScale)]
            : [(rings[0], outer), (rings[1], (Self.centreScale * outer).squareRoot()), (still, Self.centreScale)]
        var out: [Float] = []
        out.reserveCapacity(3 * (Self.pointCount * 4 + 2) + 2)
        for (ring, scale) in shapes {
            for p in ring.from + ring.to { out += [Float(p.x), Float(p.y)] }
            out += [Float(LoomGlassWaveModel.ease(max(0, min(1, ring.elapsed / ring.duration)))), Float(scale)]
        }
        return out + [Float(disc / Self.centreScale), Float(Self.handle)]
    }
}
