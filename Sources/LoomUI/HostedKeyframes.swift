import AppKit
import LoomCore

public enum LoomHostedKeyframes {
    private final class Done: NSObject, CAAnimationDelegate {
        let completion: () -> Void
        init(_ completion: @escaping () -> Void) { self.completion = completion }
        func animationDidStop(_ anim: CAAnimation, finished flag: Bool) { completion() }
    }

    public static let tracks: [String] = ["x", "y", "width", "height", "cornerRadius", "opacity", "strokeEnd"]
    public static let strokeMaskName = "loom.hostedStrokeMask"

    private static func keyPath(_ track: String) -> String {
        switch track {
        case "x", "y": return "position"
        case "width": return "bounds.size.width"
        case "height": return "bounds.size.height"
        default: return track
        }
    }

    private static func frame(_ value: Double, track: String) -> Any {
        switch track {
        case "x": return NSValue(point: NSPoint(x: value, y: 0))
        case "y": return NSValue(point: NSPoint(x: 0, y: value))
        case "strokeEnd": return NSNumber(value: min(1, max(0, value)))
        default: return NSNumber(value: value)
        }
    }

    @discardableResult
    public static func run(_ value: Value, on layer: CALayer, key: String, timing: CAMediaTimingFunction? = nil, completion: (() -> Void)? = nil) -> Bool {
        guard case let .record(record) = value, let requested = record["duration"]?.asDouble, requested > 0,
              let frames = LoomKeyframes.parse(value) else { return false }
        let present = tracks.filter { frames.values[$0] != nil }
        guard !present.isEmpty else { return false }
        var mask: CAShapeLayer?
        if present.contains("strokeEnd") {
            guard layer.mask == nil, layer.bounds.width > 0, case let .record(spec)? = record["strokeMask"],
                  let data = spec["path"]?.asString, let path = LoomEffects.path(data) else { return false }
            let box = CGFloat(max(1, spec["box"]?.asDouble ?? Double(layer.bounds.width)))
            let scale = layer.bounds.width / box
            let scaled = CGMutablePath()
            scaled.addPath(path, transform: CGAffineTransform(scaleX: scale, y: scale))
            let shape = CAShapeLayer()
            shape.name = strokeMaskName
            shape.frame = layer.bounds
            shape.path = scaled
            shape.fillColor = nil
            shape.strokeColor = CGColor(gray: 0, alpha: 1)
            shape.lineWidth = CGFloat(spec["lineWidth"]?.asDouble ?? 1) * scale
            shape.lineCap = .round
            shape.lineJoin = .round
            mask = shape
        }
        let keep = record["keep"]?.isTruthy == true
        let timeline = timing ?? LoomTiming.parse(record["timelineCurve"]).map(LoomCurve.timingFunction)
        let main = LoomCurve.timingFunction(frames.timing)
        let segments = frames.curves.map { $0.map(LoomCurve.timingFunction) }
        let now = CACurrentMediaTime()
        if mask != nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
        }
        defer { if mask != nil { CATransaction.commit() } }
        var last: (CALayer, String, CAKeyframeAnimation)?
        for track in present {
            guard let numbers = frames.values[track] else { continue }
            let host: CALayer = track == "strokeEnd" ? (mask ?? layer) : layer
            let animation = CAKeyframeAnimation(keyPath: keyPath(track))
            animation.values = numbers.map { frame($0, track: track) }
            if let times = frames.times, times.count == numbers.count { animation.keyTimes = times.map { NSNumber(value: $0) } }
            animation.calculationMode = .linear
            if let timeline {
                animation.timingFunction = timeline
            } else {
                let count = max(1, numbers.count - 1)
                if let own = frames.trackCurves[track] {
                    animation.timingFunctions = Array(repeating: LoomCurve.timingFunction(own), count: count)
                } else if let segments, !segments.isEmpty {
                    animation.timingFunctions = (0 ..< count).map { segments[min($0, segments.count - 1)] }
                } else {
                    animation.timingFunctions = Array(repeating: main, count: count)
                }
            }
            animation.isAdditive = track == "x" || track == "y"
            animation.duration = frames.duration
            if frames.delay > 0 || frames.since != nil {
                animation.beginTime = host.convertTime(frames.since ?? now, from: nil) + frames.delay
                animation.fillMode = .backwards
            }
            if keep {
                animation.fillMode = animation.fillMode == .backwards ? .both : .forwards
                animation.isRemovedOnCompletion = false
            }
            let name = present.count == 1 ? key : key + "." + track
            last = (host, name, animation)
            if track != present.last { host.add(animation, forKey: name) }
        }
        if let (host, name, animation) = last {
            if let completion { animation.delegate = Done(completion) }
            host.add(animation, forKey: name)
        }
        if let mask {
            layer.mask = mask
            let release = frames.delay + frames.duration + 0.05
            DispatchQueue.main.asyncAfter(deadline: .now() + release) { [weak layer, weak mask] in
                guard let layer, let mask, layer.mask === mask else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.mask = nil
                CATransaction.commit()
            }
        }
        return true
    }
}
