import AppKit
import LoomCore

public protocol LoomNativeAnimatedControl: LoomNativeControl {
    func apply(_ values: [String: Double])
    func handle(event name: String, arguments: [Value])
}

public extension LoomNativeAnimatedControl {
    func handle(event name: String, arguments: [Value]) {}
}

final class LoomControlTimeline {
    struct Step {
        var values: [String: Double]?
        var events: [LoomKeyframeEvent] = []
    }

    static var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    let keyframes: LoomKeyframes
    let start: CFTimeInterval
    weak var control: LoomNativeAnimatedControl?
    private let keys: [Double]
    private let segments: [(Double, Double, Double, Double)?]
    private var fired = 0
    private var delivered: [String: Double]?
    private(set) var finished = false

    init(_ k: LoomKeyframes, start: CFTimeInterval) {
        keyframes = k
        self.start = start
        let count = k.params.values.map(\.count).max() ?? 2
        keys = k.times.flatMap { $0.count == count ? $0 : nil } ?? (0..<count).map { Double($0) / Double(max(1, count - 1)) }
        let main = LoomControlTimeline.points(LoomCurve.timingFunction(k.timing))
        let own = k.curves.map { $0.map { LoomControlTimeline.points(LoomCurve.timingFunction($0)) } }
        segments = (0..<max(1, count - 1)).map { index in
            if let own, !own.isEmpty { return own[min(index, own.count - 1)] }
            return main
        }
    }

    private static func points(_ f: CAMediaTimingFunction) -> (Double, Double, Double, Double)? {
        var c1: [Float] = [0, 0], c2: [Float] = [0, 0]
        f.getControlPoint(at: 1, values: &c1)
        f.getControlPoint(at: 2, values: &c2)
        if c1 == [0, 0] && c2 == [1, 1] { return nil }
        return (Double(c1[0]), Double(c1[1]), Double(c2[0]), Double(c2[1]))
    }

    func values(at u: Double) -> [String: Double] {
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
            if let curve = segments[min(index, segments.count - 1)] { f = LoomTransformComposer.bezier(curve.0, curve.1, curve.2, curve.3, f) }
            out[name] = frames[index] + (frames[index + 1] - frames[index]) * f
        }
        return out
    }

    func redeliver() {
        delivered = nil
    }

    func step(at now: CFTimeInterval, reduced: Bool) -> Step {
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
        var result = Step()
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

extension LoomView {
    var animationLocalTime: CFTimeInterval {
        layer.map { $0.convertTime(CACurrentMediaTime(), from: nil) } ?? CACurrentMediaTime()
    }

    func syncControlTimeline(_ control: LoomNativeAnimatedControl, _ e: Element, id: ObjectIdentifier) {
        let k = e.style.keyframes.flatMap { $0.params.isEmpty && $0.events.isEmpty ? nil : $0 }
        if let current = controlTimelines[id], current.keyframes == k {
            guard current.control !== control else { return }
            current.control = control
            current.redeliver()
            tickControlTimelines(force: true)
            return
        }
        guard let k else {
            if controlTimelines.removeValue(forKey: id) != nil { stopControlTimelinesIfIdle() }
            return
        }
        let anchor = k.since.map { since in layer.map { $0.convertTime(since, from: nil) } ?? since } ?? animationLocalTime
        let timeline = LoomControlTimeline(k, start: anchor + k.delay)
        timeline.control = control
        controlTimelines[id] = timeline
        tickControlTimelines()
        if controlTimelineStop == nil, controlTimelines.values.contains(where: { !$0.finished }) {
            controlTimelineStop = loomFrames(maxFps: 0) { [weak self] _ in self?.tickControlTimelines() }
        }
    }

    func tickControlTimelines(force: Bool = false) {
        let now = animationLocalTime
        let reduced = LoomControlTimeline.reducesMotion()
        for (id, timeline) in controlTimelines where !timeline.finished || force {
            guard let control = timeline.control else {
                controlTimelines[id] = nil
                continue
            }
            let step = timeline.step(at: now, reduced: reduced)
            if let values = step.values { control.apply(values) }
            for event in step.events { control.handle(event: event.name, arguments: event.arguments) }
        }
        stopControlTimelinesIfIdle()
    }

    func stopControlTimelinesIfIdle() {
        guard controlTimelineStop != nil, !controlTimelines.values.contains(where: { !$0.finished }) else { return }
        controlTimelineStop?()
        controlTimelineStop = nil
    }

    public func controlParameters(id: String, elapsed: Double) -> [String: Double]? {
        guard let e = element(id: id), let k = e.style.keyframes, !k.params.isEmpty else { return nil }
        return LoomControlTimeline(k, start: 0).step(at: elapsed, reduced: false).values
    }
}
