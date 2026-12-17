import AppKit
import LoomCore

final class LoomKeyframeMirror {
    let id: String
    weak var target: NSView?
    var applied: LoomKeyframes?
    var completion: (() -> Void)?
    let holdsLastFrame: Bool

    init(id: String, target: NSView, holdsLastFrame: Bool, completion: (() -> Void)?) {
        self.id = id
        self.target = target
        self.holdsLastFrame = holdsLastFrame
        self.completion = completion
    }
}

final class LoomKeyframeMirrorEnd: NSObject, CAAnimationDelegate {
    private var completion: (() -> Void)?

    init(_ completion: @escaping () -> Void) {
        self.completion = completion
    }

    func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        let done = completion
        completion = nil
        if flag { done?() }
    }
}

enum LoomKeyframeMirroring {
    static let keyPrefix = "loom.mirror."
    static let maskName = "loom.mirror.mask"
    static let transformTracks = ["x", "y", "scale", "scaleX", "scaleY", "rotation"]
    static let keys = [keyPrefix + "transform", keyPrefix + "opacity"] + LoomKeyframes.maskTracks.map { keyPrefix + $0 }

    static func remove(from view: NSView) {
        guard let layer = view.layer else { return }
        for key in keys { layer.removeAnimation(forKey: key) }
        if layer.mask?.name == maskName { layer.mask = nil }
    }

    static func sample(_ values: [Double], times: [Double]?, at fraction: Double) -> Double {
        guard values.count > 1 else { return values.first ?? 0 }
        let keyTimes = times?.count == values.count ? times! : (0..<values.count).map { Double($0) / Double(values.count - 1) }
        if fraction <= keyTimes[0] { return values[0] }
        for i in 1..<values.count where fraction <= keyTimes[i] {
            let span = keyTimes[i] - keyTimes[i - 1]
            let t = span > 0 ? (fraction - keyTimes[i - 1]) / span : 1
            return values[i - 1] + (values[i] - values[i - 1]) * t
        }
        return values[values.count - 1]
    }

    @discardableResult
    static func apply(_ k: LoomKeyframes, to view: NSView, maximumDuration: Double, maximumRepeats: Float, holdsLastFrame: Bool = false, completion: (() -> Void)?) -> Bool {
        if view.layer == nil { view.wantsLayer = true }
        guard let layer = view.layer else { return false }
        remove(from: view)
        let duration = min(k.duration, maximumDuration)
        let main = LoomCurve.timingFunction(k.timing)
        let segments = k.curves.map { $0.map(LoomCurve.timingFunction) }
        var end: LoomKeyframeMirrorEnd? = completion.map { LoomKeyframeMirrorEnd($0) }
        func make(_ path: String, _ values: [Any], additive: Bool, track: String?, times: [Double]?) -> CAAnimation {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            if let times, times.count == values.count { a.keyTimes = times.map { NSNumber(value: $0) } }
            let n = max(1, values.count - 1)
            if let track, let own = k.trackCurves[track] {
                a.timingFunctions = Array(repeating: LoomCurve.timingFunction(own), count: n)
            } else if let segments, !segments.isEmpty {
                a.timingFunctions = (0..<n).map { segments[min($0, segments.count - 1)] }
            } else {
                a.timingFunctions = Array(repeating: main, count: n)
            }
            a.isAdditive = additive
            a.duration = duration
            a.repeatCount = min(k.repeatCount, maximumRepeats)
            a.autoreverses = k.autoreverse
            if a.repeatCount == .infinity { a.isRemovedOnCompletion = false }
            if holdsLastFrame {
                a.isRemovedOnCompletion = false
                a.fillMode = .forwards
            }
            if k.delay > 0 || k.since != nil {
                let start = k.since.map { layer.convertTime($0, from: nil) } ?? layer.convertTime(CACurrentMediaTime(), from: nil)
                a.beginTime = start + min(k.delay, maximumDuration)
                a.fillMode = holdsLastFrame ? .both : .backwards
            }
            if let delegate = end {
                a.delegate = delegate
                end = nil
            }
            return a
        }
        let flippedSuperview = view.superview?.isFlipped ?? false
        let ySign: Double = flippedSuperview ? 1 : -1
        let present = transformTracks.filter { k.values[$0] != nil }
        if !present.isEmpty {
            let counts = present.compactMap { k.values[$0]?.count }
            let count = counts.max() ?? 2
            let uniform = counts.allSatisfy { $0 == count }
            let times = uniform && k.times?.count == count ? k.times : nil
            let fractions = (0..<count).map { times?[$0] ?? Double($0) / Double(max(1, count - 1)) }
            func value(_ track: String, _ i: Int, _ fallback: Double) -> Double {
                guard let values = k.values[track] else { return fallback }
                return uniform ? values[i] : sample(values, times: k.times?.count == values.count ? k.times : nil, at: fractions[i])
            }
            let size = layer.bounds.size
            let center = CGPoint(x: size.width * (0.5 - layer.anchorPoint.x), y: size.height * (0.5 - layer.anchorPoint.y))
            let transforms: [NSValue] = (0..<count).map { i in
                let scale = value("scale", i, 1)
                let sx = CGFloat(scale * value("scaleX", i, 1)), sy = CGFloat(scale * value("scaleY", i, 1))
                let angle = CGFloat(value("rotation", i, 0) * .pi / 180 * ySign)
                var t = CATransform3DMakeTranslation(center.x + CGFloat(value("x", i, 0)), center.y + CGFloat(value("y", i, 0) * ySign), 0)
                if angle != 0 { t = CATransform3DRotate(t, angle, 0, 0, 1) }
                t = CATransform3DScale(t, sx, sy, 1)
                t = CATransform3DTranslate(t, -center.x, -center.y, 0)
                return NSValue(caTransform3D: CATransform3DConcat(t, layer.transform))
            }
            layer.add(make("transform", transforms, additive: false, track: present.count == 1 ? present[0] : nil, times: times), forKey: keyPrefix + "transform")
        }
        if let opacities = k.values["opacity"] {
            let model = Double(layer.opacity)
            layer.add(make("opacity", opacities.map { NSNumber(value: min(1, max(0, $0)) * model) }, additive: false, track: "opacity", times: k.times), forKey: keyPrefix + "opacity")
        }
        if k.values.keys.contains(where: LoomKeyframes.maskTracks.contains) {
            let down = layer.superlayer.map { layer.convert(CGPoint(x: 0, y: 1), to: $0).y - layer.convert(CGPoint.zero, to: $0).y } ?? (view.isFlipped == flippedSuperview ? 1 : -1)
            Renderer.applyKeyframeMask(k, to: layer, name: maskName, ySign: ySign * (down < 0 ? -1 : 1)) { path, values, additive, track in
                make(path, values, additive: additive, track: track, times: k.times)
            }
            if let mask = layer.mask, mask.name == maskName {
                for track in LoomKeyframes.maskTracks {
                    if let animation = mask.animation(forKey: "loom.kf." + track) {
                        mask.removeAnimation(forKey: "loom.kf." + track)
                        mask.add(animation, forKey: keyPrefix + track)
                    }
                }
            }
        }
        if let end {
            DispatchQueue.main.async { end.animationDidStop(CAAnimation(), finished: true) }
        }
        return true
    }
}

extension LoomView {
    @discardableResult
    public func mirrorKeyframes(of id: String, onto target: NSView, holdsLastFrame: Bool = false, completion: (() -> Void)? = nil) -> Bool {
        stopMirroringKeyframes(onto: target)
        let mirror = LoomKeyframeMirror(id: id, target: target, holdsLastFrame: holdsLastFrame, completion: completion)
        keyframeMirrors.append(mirror)
        sync(mirror)
        return mirror.applied != nil
    }

    public func stopMirroringKeyframes(onto target: NSView) {
        keyframeMirrors.removeAll { mirror in
            guard mirror.target === target || mirror.target == nil else { return false }
            if let view = mirror.target { LoomKeyframeMirroring.remove(from: view) }
            return true
        }
    }

    public func forgetKeyframeMirrors() {
        keyframeMirrors.removeAll()
    }

    func syncKeyframeMirrors() {
        keyframeMirrors.removeAll { $0.target == nil }
        for mirror in keyframeMirrors { sync(mirror) }
    }

    private func sync(_ mirror: LoomKeyframeMirror) {
        guard let target = mirror.target else { return }
        let frames = element(id: mirror.id)?.style.keyframes
        guard frames != mirror.applied else { return }
        mirror.applied = frames
        guard let frames else {
            LoomKeyframeMirroring.remove(from: target)
            return
        }
        let completion = mirror.completion
        mirror.completion = nil
        LoomKeyframeMirroring.apply(frames, to: target, maximumDuration: renderer.limits.duration, maximumRepeats: renderer.limits.repeats, holdsLastFrame: mirror.holdsLastFrame, completion: completion)
    }
}
