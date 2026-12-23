public struct LoomControlKeyframeStep: Equatable {
    public var values: [String: Double]?
    public var events: [LoomKeyframeEvent]

    public init(values: [String: Double]? = nil, events: [LoomKeyframeEvent] = []) {
        self.values = values
        self.events = events
    }
}

public struct LoomControlKeyframeTimeline {
    public let keyframes: LoomKeyframes
    public let start: Double
    private let keys: [Double]
    private let segments: [LoomTimingCurve?]
    private var fired = 0
    private var delivered: [String: Double]?
    public private(set) var finished = false

    public init(_ k: LoomKeyframes, start: Double) {
        keyframes = k
        self.start = start
        let count = k.params.values.map(\.count).max() ?? 2
        keys = k.times.flatMap { $0.count == count ? $0 : nil } ?? (0..<count).map { Double($0) / Double(max(1, count - 1)) }
        let main = Self.curve(k.timing)
        let own = k.curves.map { $0.map(Self.curve) }
        segments = (0..<max(1, count - 1)).map { index in
            if let own, !own.isEmpty { return own[min(index, own.count - 1)] }
            return main
        }
    }

    private static func curve(_ timing: LoomTiming) -> LoomTimingCurve? {
        switch timing {
        case .named("linear"), .bezier(0, 0, 1, 1):
            return nil
        case .named("easeIn"), .named("easeOut"), .named("easeInOut"), .named("default"):
            return LoomTimingCurve(timing)
        case .named:
            return LoomTimingCurve(.named("default"))
        case .bezier:
            return LoomTimingCurve(timing)
        }
    }

    public func values(at u: Double) -> [String: Double] {
        var out: [String: Double] = [:]
        for (name, frames) in keyframes.params {
            let times = frames.count == keys.count ? keys : (0..<frames.count).map { Double($0) / Double(max(1, frames.count - 1)) }
            guard u > times[0] else {
                out[name] = frames[0]
                continue
            }
            guard u < times[times.count - 1] else {
                out[name] = frames[frames.count - 1]
                continue
            }
            var index = 0
            while index < times.count - 2, u >= times[index + 1] { index += 1 }
            let span = times[index + 1] - times[index]
            var f = span > 0 ? (u - times[index]) / span : 1
            if let segment = segments[min(index, segments.count - 1)] { f = segment.value(at: f) }
            out[name] = frames[index] + (frames[index + 1] - frames[index]) * f
        }
        return out
    }

    public mutating func redeliver() {
        delivered = nil
    }

    public mutating func step(at now: Double, reduced: Bool) -> LoomControlKeyframeStep {
        let k = keyframes
        let duration = max(0.001, k.duration)
        let cycle = duration * (k.autoreverse ? 2 : 1)
        let total = k.repeatCount == .infinity ? Double.infinity : cycle * Double(max(1, k.repeatCount))
        let elapsed = reduced ? total : now - start + k.offset
        var u: Double
        if elapsed >= total {
            finished = true
            u = k.autoreverse ? 0 : 1
        } else if elapsed <= 0 {
            u = 0
        } else {
            let phase = elapsed.truncatingRemainder(dividingBy: cycle) / duration
            u = phase > 1 ? 2 - phase : phase
        }
        var result = LoomControlKeyframeStep()
        if !reduced {
            let pass = min(elapsed, duration) / duration
            while fired < k.events.count, k.events[fired].at <= pass || finished {
                result.events.append(k.events[fired])
                fired += 1
            }
        } else {
            fired = k.events.count
        }
        if !k.params.isEmpty {
            let values = values(at: u)
            if values != delivered {
                delivered = values
                result.values = values
            }
        }
        return result
    }
}
