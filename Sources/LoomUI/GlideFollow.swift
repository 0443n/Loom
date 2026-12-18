import AppKit

public enum LoomGlideFollow {
    public static func keyframes(times pathTimes: [CFTimeInterval], offsets pathOffsets: [CGFloat], origin: CGFloat = 0, kinks: [CGFloat], base: CGFloat,
                                 position: (CGFloat) -> CGFloat?) -> (times: [CFTimeInterval], values: [CGFloat]) {
        let count = min(pathTimes.count, pathOffsets.count)
        guard count > 0 else { return ([], []) }
        var times: [CFTimeInterval] = []
        var values: [CGFloat] = []
        times.reserveCapacity(count + kinks.count * 2)
        values.reserveCapacity(count + kinks.count * 2)
        var last = base
        var crossings: [CGFloat] = []
        crossings.reserveCapacity(kinks.count)
        for index in 0 ..< count {
            let time = pathTimes[index]
            let track = origin + pathOffsets[index]
            if index > 0 {
                let previous = origin + pathOffsets[index - 1]
                let previousTime = pathTimes[index - 1]
                crossings.removeAll(keepingCapacity: true)
                for kink in kinks where (previous - kink) * (track - kink) < 0 {
                    crossings.append((kink - previous) / (track - previous))
                }
                if crossings.count > 1 { crossings.sort() }
                for progress in crossings {
                    last = position(previous + (track - previous) * progress) ?? last
                    times.append(previousTime + (time - previousTime) * Double(progress))
                    values.append(last - base)
                }
            }
            last = position(track) ?? last
            times.append(time)
            values.append(last - base)
        }
        return (times, values)
    }
}

public final class LoomGlideFollower {
    public enum Outcome {
        case installed
        case shifted
        case kept
        case stopped
    }

    private struct Installed {
        weak var layer: CALayer?
        let times: [CFTimeInterval]
        let positions: [CGFloat]
        let base: CGFloat
        let begin: CFTimeInterval
        let span: CFTimeInterval

        func matches(_ times: [CFTimeInterval], _ values: [CGFloat], base: CGFloat) -> Bool {
            guard times.count == self.times.count, values.count == positions.count else { return false }
            for index in times.indices where abs(times[index] - self.times[index]) > 0.000001 || abs(values[index] + base - positions[index]) > 0.001 {
                return false
            }
            return true
        }
    }

    public let key: String
    private let shiftKey: String
    private var installed: [ObjectIdentifier: Installed] = [:]

    public init(key: String) {
        self.key = key
        shiftKey = key + ".shift"
    }

    public var isEmpty: Bool { installed.isEmpty }

    @discardableResult
    public func follow(_ layer: CALayer, path: LoomGlidePath, origin: CGFloat = 0, kinks: [CGFloat], base: CGFloat, position: (CGFloat) -> CGFloat?) -> Outcome {
        let (times, values) = LoomGlideFollow.keyframes(times: path.times, offsets: path.offsets, origin: origin, kinks: kinks, base: base, position: position)
        return follow(layer, times: times, values: values, base: base, content: path.content)
    }

    @discardableResult
    public func follow(_ layer: CALayer, times: [CFTimeInterval], values: [CGFloat], base: CGFloat, content: CALayer) -> Outcome {
        guard let first = times.first, let last = times.last, values.contains(where: { abs($0) > 0.01 }) else {
            stop(layer)
            return .stopped
        }
        let id = ObjectIdentifier(layer)
        if let current = installed[id], current.layer === layer, current.matches(times, values, base: base), layer.animation(forKey: key) != nil {
            let shift = current.base - base
            if shift == 0 {
                if layer.animation(forKey: shiftKey) != nil { layer.removeAnimation(forKey: shiftKey) }
                return .kept
            }
            let offset = CGPoint(x: 0, y: shift)
            let animation = LoomRowMotion.positionAnimation(from: offset, to: offset)
            animation.isAdditive = true
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            animation.beginTime = current.begin
            animation.duration = current.span
            layer.add(animation, forKey: shiftKey)
            return .shifted
        }
        layer.removeAnimation(forKey: shiftKey)
        let span = max(last - first, 1.0 / 240)
        let begin = layer.convertTime(first, from: content)
        if installed.count > 64 { installed = installed.filter { $0.value.layer != nil } }
        installed[id] = Installed(layer: layer, times: times, positions: values.map { $0 + base }, base: base, begin: begin, span: span)
        layer.add(LoomRowMotion.glide(values: values, keyTimes: times.map { NSNumber(value: ($0 - first) / span) }, beginTime: begin, duration: span), forKey: key)
        return .installed
    }

    public func stop(_ layer: CALayer) {
        guard !installed.isEmpty, installed.removeValue(forKey: ObjectIdentifier(layer)) != nil else { return }
        layer.removeAnimation(forKey: key)
        layer.removeAnimation(forKey: shiftKey)
    }

    public func stopAll() {
        guard !installed.isEmpty else { return }
        for entry in installed.values {
            entry.layer?.removeAnimation(forKey: key)
            entry.layer?.removeAnimation(forKey: shiftKey)
        }
        installed.removeAll()
    }

    public func forgetAll() {
        installed.removeAll()
    }
}
