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

    weak var layer: LoomLayer?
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

    func apply(at now: CFTimeInterval, force: Bool) {
        guard let layer, layer.sampledTrack === self, let u = progress(at: now) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in channels.indices {
            let v = LoomSampledTrack.value(channels[index], at: u)
            guard force || channels[index].shown != v else { continue }
            channels[index].shown = v
            if channels[index].path == "opacity" {
                layer.opacity = Float(v)
            } else {
                layer.setValue(v, forKeyPath: channels[index].path)
            }
        }
        if !frames.isEmpty {
            let index = frameIndex(at: u)
            if force || index != shownFrame {
                shownFrame = index
                let frame = frames[index]
                layer.contents = frame is NSNull ? nil : frame
            }
        }
        CATransaction.commit()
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
    private var stop: (() -> Void)?

    var count: Int { tracks.count }
    var running: Bool { stop != nil }

    init(renderer: Renderer) {
        self.renderer = renderer
    }

    var now: CFTimeInterval { local(CACurrentMediaTime()) }

    private func local(_ media: CFTimeInterval) -> CFTimeInterval {
        guard let view = renderer?.hostView as? LoomView, let layer = view.layer else { return media }
        if layer.speed == 0 { return layer.timeOffset }
        return layer.convertTime(media, from: nil)
    }

    func add(_ track: LoomSampledTrack, to layer: LoomLayer) {
        layer.sampledTrack = track
        tracks[ObjectIdentifier(layer)] = track
        track.apply(at: now, force: true)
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
        track.apply(at: now, force: true)
        if track.finished { finish(track, layer) }
    }

    func cancel(_ layer: LoomLayer) {
        guard let track = layer.sampledTrack else { return }
        layer.sampledTrack = nil
        tracks[ObjectIdentifier(layer)] = nil
        restore(track, layer)
        stopIfIdle()
    }

    func tick() {
        let target = (renderer?.hostView as? LoomView)?.frameClock?.frameTarget ?? 0
        let time = local(target > 0 ? target : CACurrentMediaTime())
        for (id, track) in tracks {
            guard let layer = track.layer, layer.sampledTrack === track else {
                tracks[id] = nil
                continue
            }
            track.apply(at: time, force: false)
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
        guard tracks.isEmpty, let stop else { return }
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
        var timed = k
        timed.duration = min(k.duration, limits.duration)
        timed.delay = min(k.delay, limits.duration)
        timed.repeatCount = min(k.repeatCount, limits.repeats)
        let anchor = k.since.map { l.convertTime($0, from: nil) } ?? view.animationLocalTime
        let track = LoomSampledTrack(layer: l, start: anchor + timed.delay, keyframes: timed, channels: channels, frameKeys: frameKeys, frames: frames)
        sampled.add(track, to: l)
        return rest
    }
}
