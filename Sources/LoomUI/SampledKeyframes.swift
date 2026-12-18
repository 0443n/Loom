import AppKit
import LoomCore

final class LoomSampledTrack {
    struct Channel {
        let path: String
        let keys: [Double]
        let values: [Double]
        let curves: [(Double, Double, Double, Double)?]
        var shown: Double?
    }

    struct Warp {
        let u: Double
        let t: Double
        let timeline: LoomKeyframeTimeline
        let duration: Double

        func map(_ key: Double) -> Double {
            let span = timeline.to - timeline.from
            return LoomSampledTrack.inverse(timeline.curve, min(1, max(0, (key * duration - timeline.from) / span)))
        }
    }

    final class Group {
        let head: CALayer
        let copies: [CALayer]
        let frames: [Any]
        var offsets: [Channel]
        var fades: [Channel]

        init(head: CALayer, copies: [CALayer], frames: [Any], offsets: [Channel], fades: [Channel]) {
            self.head = head
            self.copies = copies
            self.frames = frames
            self.offsets = offsets
            self.fades = fades
        }

        func remove() {
            head.removeFromSuperlayer()
            copies.forEach { $0.removeFromSuperlayer() }
        }
    }

    weak var layer: LoomLayer?
    weak var clock: Element?
    var group: Group?
    let start: CFTimeInterval
    let duration: Double
    let repeatCount: Float
    let autoreverse: Bool
    let offset: Double
    var channels: [Channel]
    let frameKeys: [Double]
    let frames: [Any]
    var shownFrame = -2
    private(set) var finished = false

    init(layer: LoomLayer, start: CFTimeInterval, keyframes k: LoomKeyframes, channels: [Channel], frameKeys: [Double], frames: [Any]) {
        self.layer = layer
        self.start = start
        duration = max(0.001, k.duration)
        repeatCount = k.repeatCount
        autoreverse = k.autoreverse
        offset = k.offset
        self.channels = channels
        self.frameKeys = frameKeys
        self.frames = frames
    }

    var writesText: Bool { !frames.isEmpty }
    var writesOpacity: Bool { channels.contains { $0.path == "opacity" } }
    var writesTransform: Bool { channels.contains { $0.path != "opacity" } }

    func warp(at now: CFTimeInterval, _ timeline: LoomKeyframeTimeline, since: CFTimeInterval) -> Warp? {
        let u = (now - since) / timeline.duration
        if u >= 1 {
            finished = true
            return nil
        }
        let t = u < 0 ? -Double.infinity : (timeline.from + (timeline.to - timeline.from) * LoomSampledTrack.forward(timeline.curve, u)) / duration
        return Warp(u: max(0, u), t: t, timeline: timeline, duration: duration)
    }

    func progress(at now: CFTimeInterval) -> Double? {
        let cycle = duration * (autoreverse ? 2 : 1)
        let total = repeatCount == .infinity ? Double.infinity : cycle * Double(max(1, repeatCount))
        let elapsed = now - start + offset
        if elapsed >= total {
            finished = true
            return nil
        }
        if elapsed <= 0 { return 0 }
        let phase = elapsed.truncatingRemainder(dividingBy: cycle) / duration
        return phase > 1 ? 2 - phase : phase
    }

    static func value(_ c: Channel, at w: Warp) -> Double {
        let keys = c.keys, values = c.values
        guard w.t >= keys[0] else { return values[0] }
        guard w.t < keys[keys.count - 1] else { return values[values.count - 1] }
        var index = 0
        while index < keys.count - 2, w.t >= keys[index + 1] { index += 1 }
        let m0 = w.map(keys[index]), m1 = w.map(keys[index + 1])
        var f = m1 > m0 ? (w.u - m0) / (m1 - m0) : 1
        if let curve = c.curves[min(index, c.curves.count - 1)] { f = LoomTransformComposer.bezier(curve.0, curve.1, curve.2, curve.3, f) }
        return values[index] + (values[index + 1] - values[index]) * f
    }

    static func value(_ c: Channel, at u: Double) -> Double {
        let keys = c.keys, values = c.values
        guard u >= keys[0] else { return values[0] }
        guard u < keys[keys.count - 1] else { return values[values.count - 1] }
        var index = 0
        while index < keys.count - 2, u >= keys[index + 1] { index += 1 }
        let span = keys[index + 1] - keys[index]
        var f = span > 0 ? (u - keys[index]) / span : 1
        if let curve = c.curves[min(index, c.curves.count - 1)] { f = LoomTransformComposer.bezier(curve.0, curve.1, curve.2, curve.3, f) }
        return values[index] + (values[index + 1] - values[index]) * f
    }

    func frameIndex(at u: Double) -> Int {
        var index = 0
        while index < frames.count - 1, u >= frameKeys[index + 1] { index += 1 }
        return index
    }

    func apply(at now: CFTimeInterval, timeline: (LoomKeyframeTimeline, CFTimeInterval)?, force: Bool) {
        guard let layer, layer.sampledTrack === self else { return }
        var warp: Warp?
        var u = 0.0
        if let timeline {
            guard let w = self.warp(at: now, timeline.0, since: timeline.1) else { return }
            warp = w
        } else {
            guard let p = progress(at: now) else { return }
            u = p
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        func sample(_ c: Channel) -> Double { warp.map { LoomSampledTrack.value(c, at: $0) } ?? LoomSampledTrack.value(c, at: u) }
        for index in channels.indices {
            let v = sample(channels[index])
            guard force || channels[index].shown != v else { continue }
            channels[index].shown = v
            if channels[index].path == "opacity" {
                if let group { group.head.opacity = Float(v) } else { layer.opacity = Float(v) }
            } else {
                layer.setValue(v, forKeyPath: channels[index].path)
            }
        }
        if let group {
            if layer.modelOpacity != 1 { layer.opacity = 1 }
            for index in group.copies.indices {
                let y = sample(group.offsets[index])
                if force || group.offsets[index].shown != y {
                    group.offsets[index].shown = y
                    group.copies[index].setValue(y, forKeyPath: "transform.translation.y")
                }
                let alpha = sample(group.fades[index])
                if force || group.fades[index].shown != alpha {
                    group.fades[index].shown = alpha
                    group.copies[index].opacity = Float(alpha)
                }
            }
        }
        if !frames.isEmpty {
            let index = frameIndex(at: warp?.t ?? u)
            if force || index != shownFrame {
                shownFrame = index
                let frame = frames[index]
                if let group {
                    group.head.contents = frame is NSNull ? nil : frame
                    let copy = group.frames[index]
                    for layer in group.copies { layer.contents = copy is NSNull ? nil : copy }
                } else {
                    layer.contents = frame is NSNull ? nil : frame
                }
            }
        }
        CATransaction.commit()
    }

    static func controls(_ c: LoomTiming) -> (Double, Double, Double, Double)? {
        switch c {
        case let .bezier(a, b, x, y): return (a, b, x, y)
        case let .named(name): return name == "linear" ? nil : points(LoomCurve.timingFunction(c))
        }
    }

    static func smoothstep(_ p: (Double, Double, Double, Double)) -> Bool {
        abs(p.0 - 1.0 / 3) < 1e-5 && abs(p.1) < 1e-9 && abs(p.2 - 2.0 / 3) < 1e-5 && abs(p.3 - 1) < 1e-9
    }

    static func cubic(_ a: Double, _ b: Double, _ s: Double) -> Double {
        3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s
    }

    static func solve(_ target: Double, _ a: Double, _ b: Double) -> Double {
        var lo = 0.0, hi = 1.0
        for _ in 0 ..< 52 {
            let mid = (lo + hi) / 2
            if cubic(a, b, mid) < target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    static func forward(_ c: LoomTiming, _ x: Double) -> Double {
        let x = min(1, max(0, x))
        guard let p = controls(c) else { return x }
        if smoothstep(p) { return x * x * (3 - 2 * x) }
        return cubic(p.1, p.3, solve(x, p.0, p.2))
    }

    static func inverse(_ c: LoomTiming, _ y: Double) -> Double {
        if y <= 0 { return 0 }
        if y >= 1 { return 1 }
        guard let p = controls(c) else { return y }
        if smoothstep(p) {
            let k = 1 - 2 * y
            return 0.5 - sin(atan2(k, (max(0, 1 - k * k)).squareRoot()) / 3)
        }
        return cubic(p.0, p.2, solve(y, p.1, p.3))
    }

    static func points(_ f: CAMediaTimingFunction) -> (Double, Double, Double, Double)? {
        var c1: [Float] = [0, 0], c2: [Float] = [0, 0]
        f.getControlPoint(at: 1, values: &c1)
        f.getControlPoint(at: 2, values: &c2)
        if c1 == [0, 0] && c2 == [1, 1] { return nil }
        return (Double(c1[0]), Double(c1[1]), Double(c2[0]), Double(c2[1]))
    }
}

final class LoomSampledKeyframes {
    static var enabled = true
    static let tracks = ["opacity", "x", "y"]
    static let paths = ["opacity": "opacity", "x": "transform.translation.x", "y": "transform.translation.y"]

    weak var renderer: Renderer?
    private var tracks: [ObjectIdentifier: LoomSampledTrack] = [:]
    private var anchors: [ObjectIdentifier: (LoomKeyframeTimeline, CFTimeInterval)] = [:]

    func timeline(_ track: LoomSampledTrack) -> (LoomKeyframeTimeline, CFTimeInterval)? {
        guard let clock = track.clock, let timeline = clock.style.keyframes?.timeline else { return nil }
        let key = ObjectIdentifier(clock)
        if let known = anchors[key], known.0 == timeline { return known }
        let anchored = (timeline, local(timeline.since))
        anchors[key] = anchored
        return anchored
    }
    private var stop: (() -> Void)?

    var count: Int { tracks.count }
    var running: Bool { stop != nil }

    init(renderer: Renderer) {
        self.renderer = renderer
    }

    var now: CFTimeInterval { local(CACurrentMediaTime()) }

    func local(_ media: CFTimeInterval) -> CFTimeInterval {
        guard let view = renderer?.hostView as? LoomView, let layer = view.layer else { return media }
        if layer.speed == 0 { return layer.timeOffset }
        return layer.convertTime(media, from: nil)
    }

    func add(_ track: LoomSampledTrack, to layer: LoomLayer) {
        layer.sampledTrack = track
        tracks[ObjectIdentifier(layer)] = track
        track.apply(at: now, timeline: timeline(track), force: true)
        if track.finished {
            finish(track, layer)
            return
        }
        if stop == nil, let view = renderer?.hostView as? LoomView {
            stop = view.loomFrames(maxFps: 0) { [weak self] _ in self?.tick() }
        }
    }

    func reapply(_ layer: LoomLayer) {
        guard let track = layer.sampledTrack else { return }
        track.apply(at: now, timeline: timeline(track), force: true)
        if track.finished { finish(track, layer) }
    }

    func cancel(_ layer: LoomLayer) {
        guard let track = layer.sampledTrack else { return }
        layer.sampledTrack = nil
        tracks[ObjectIdentifier(layer)] = nil
        restore(track, layer)
        stopIfIdle()
    }

    func retime(_ owner: Element) {
        let time = now
        for (_, track) in tracks where track.clock === owner {
            guard let layer = track.layer, layer.sampledTrack === track else { continue }
            track.apply(at: time, timeline: timeline(track), force: true)
            if track.finished { finish(track, layer) }
        }
    }

    func tick() {
        let target = (renderer?.hostView as? LoomView)?.frameClock?.frameTarget ?? 0
        let time = local(target > 0 ? target : CACurrentMediaTime())
        for (id, track) in tracks {
            guard let layer = track.layer, layer.sampledTrack === track else {
                tracks[id] = nil
                continue
            }
            track.apply(at: time, timeline: track.clock == nil ? nil : timeline(track), force: false)
            if track.finished { finish(track, layer) }
        }
        stopIfIdle()
    }

    private func finish(_ track: LoomSampledTrack, _ layer: LoomLayer) {
        layer.sampledTrack = nil
        tracks[ObjectIdentifier(layer)] = nil
        restore(track, layer)
        stopIfIdle()
    }

    private func stopIfIdle() {
        guard tracks.isEmpty else { return }
        anchors.removeAll()
        guard let stop else { return }
        self.stop = nil
        stop()
    }

    private func restore(_ track: LoomSampledTrack, _ layer: LoomLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let e = layer.owner {
            if track.writesOpacity {
                let opacity = Float(e.style.opacity)
                if layer.modelOpacity != opacity { layer.opacity = opacity }
            }
            if track.writesTransform { renderer?.applyTransform(e, layer, e.style) }
        }
        track.group?.remove()
        track.group = nil
        if track.writesText, let text = layer as? TextLayer { text.endSampledText() }
        CATransaction.commit()
    }
}

extension Renderer {
    func sampleKeyframes(_ e: Element, _ l: LoomLayer, _ k: LoomKeyframes) -> LoomKeyframes? {
        guard LoomSampledKeyframes.enabled, k.since != nil || k.delay == 0, !k.globalPhase, e.style.scrub == nil, k.settle == 0, k.lists["matrix"] == nil,
              let view = hostView as? LoomView, view.trust != .untrusted else { return nil }
        let evenly: (Int) -> [Double] = { n in (0 ..< n).map { Double($0) / Double(max(1, n - 1)) } }
        let main = LoomSampledTrack.points(LoomCurve.timingFunction(k.timing))
        let segments = k.curves.map { $0.map { LoomSampledTrack.points(LoomCurve.timingFunction($0)) } }
        var channels: [LoomSampledTrack.Channel] = []
        var rest = k
        rest.sampled = false
        for track in LoomSampledKeyframes.tracks {
            guard let values = k.values[track], let path = LoomSampledKeyframes.paths[track] else { continue }
            let keys = k.times.flatMap { $0.count == values.count ? $0 : nil } ?? evenly(values.count)
            let n = max(1, values.count - 1)
            let curves: [(Double, Double, Double, Double)?]
            if let own = k.trackCurves[track] {
                curves = [LoomSampledTrack.points(LoomCurve.timingFunction(own))]
            } else if let segments, !segments.isEmpty {
                curves = (0 ..< n).map { segments[min($0, segments.count - 1)] }
            } else {
                curves = [main]
            }
            let sign: Double = track == "x" && e.mirroredInParent ? -1 : 1
            channels.append(.init(path: path, keys: keys, values: values.map { $0 * sign }, curves: curves))
            rest.values[track] = nil
        }
        var frameKeys: [Double] = []
        var frames: [Any] = []
        if let texts = k.lists["text"], let text = l as? TextLayer, (text.box?.string.length ?? 0) == 0, text.glyphs == nil, text.textTrack == nil, !TextLayer.reducesMotion(),
           text.bounds.width > 0, text.bounds.height > 0, let drawn = textFrames(e, text, texts) {
            frames = drawn
            if let times = k.times, times.count == drawn.count {
                frameKeys = times + [1]
            } else {
                frameKeys = (0 ... drawn.count).map { Double($0) / Double(max(1, drawn.count)) }
            }
            rest.lists["text"] = nil
            text.beginSampledText()
        }
        guard !channels.isEmpty || !frames.isEmpty else { return nil }
        var group: LoomSampledTrack.Group?
        if let copies = k.copies, !frames.isEmpty, let text = l as? TextLayer, let y = channels.first(where: { $0.path == "transform.translation.y" }), y.values.count == copies.spacing.count,
           let texts = k.lists["text"], let copyFrames = textFrames(e, text, texts, color: ColorRef(copies.color).map { theme.color($0, default: "secondary") } ?? theme.color(nil, default: "secondary")) {
            func layer() -> CALayer {
                let c = CALayer()
                c.anchorPoint = .zero
                c.frame = text.bounds
                c.contentsGravity = .center
                c.contentsScale = text.contentsScale
                c.opacity = 0
                return c
            }
            let head = layer()
            let others = (1 ..< copies.count).map { _ in layer() }
            func weight(_ n: Int, _ i: Int) -> Double { n >= 0 && n < copies.weights.count && i < copies.weights[n].count ? copies.weights[n][i] : 0 }
            let offsets = (1 ..< copies.count).map { i in
                LoomSampledTrack.Channel(path: "copy", keys: y.keys, values: copies.spacing.indices.map { j in
                    let n = Int(copies.counts[j].rounded())
                    return n > 1 ? -copies.spacing[j] * min(1, Double(i) / Double(n - 1)) : 0
                }, curves: y.curves)
            }
            let fades = (1 ..< copies.count).map { i in
                LoomSampledTrack.Channel(path: "copy", keys: y.keys, values: copies.spacing.indices.map { j in
                    let n = Int(copies.counts[j].rounded())
                    return n > i ? copies.alpha[j] * weight(n, i) : 0
                }, curves: y.curves)
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            text.addSublayer(head)
            others.forEach { text.addSublayer($0) }
            text.opacity = 1
            CATransaction.commit()
            group = LoomSampledTrack.Group(head: head, copies: others, frames: copyFrames, offsets: offsets, fades: fades)
        }
        var timed = k
        timed.duration = min(k.duration, limits.duration)
        timed.delay = min(k.delay, limits.duration)
        timed.repeatCount = min(k.repeatCount, limits.repeats)
        let anchor = k.since.map { l.convertTime($0, from: nil) } ?? view.animationLocalTime
        let track = LoomSampledTrack(layer: l, start: anchor + timed.delay, keyframes: timed, channels: channels, frameKeys: frameKeys, frames: frames)
        track.group = group
        if timed.repeatCount == 0, !timed.autoreverse {
            var parent = e.parent
            while let p = parent {
                if p.style.keyframes?.timeline != nil {
                    track.clock = p
                    break
                }
                parent = p.parent
            }
        }
        sampled.add(track, to: l)
        return rest
    }
}
