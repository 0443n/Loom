import AppKit
import CoreText
import LoomCore

public struct LoomTextPathSpec: Equatable {
    public var rect: CGRect?
    public var radius: CGFloat
    public var offset: CGFloat
    public var speed: CGFloat
    public var inset: CGFloat
    public var centered: Bool
    public var copies: Int
    public var tracking: CGFloat

    public init?(_ value: Value) {
        guard case let .record(r) = value else { return nil }
        if case let .list(l)? = r["rect"], l.count == 4, let x = l[0].asDouble, let y = l[1].asDouble, let w = l[2].asDouble, let h = l[3].asDouble,
           [x, y, w, h].allSatisfy({ $0.isFinite }), w > 0, h > 0 {
            rect = CGRect(x: x, y: y, width: w, height: h)
        } else {
            rect = nil
        }
        func number(_ key: String) -> CGFloat {
            guard let v = r[key]?.asDouble, v.isFinite else { return 0 }
            return CGFloat(v)
        }
        radius = max(0, number("radius"))
        offset = number("offset")
        speed = max(0, min(10_000, number("speed")))
        inset = number("inset")
        centered = r["anchor"]?.asString == "center"
        copies = max(1, min(8, r["repeat"]?.asInt ?? 1))
        tracking = max(-1000, min(1000, number("tracking")))
    }
}

public struct LoomRoundedRectPath {
    public let rect: CGRect
    public let radius: CGFloat
    private let segments: [CGFloat]
    public let length: CGFloat

    public init(rect: CGRect, radius: CGFloat) {
        let r = max(0, min(radius, rect.width / 2, rect.height / 2))
        self.rect = rect
        self.radius = r
        let w = rect.width - 2 * r, h = rect.height - 2 * r, arc = CGFloat.pi * r / 2
        segments = [w, arc, h, arc, w, arc, h, arc]
        length = segments.reduce(0, +)
    }

    public func point(at distance: CGFloat) -> (point: CGPoint, angle: CGFloat) {
        guard length > 0 else { return (CGPoint(x: rect.midX, y: rect.midY), 0) }
        var d = distance.truncatingRemainder(dividingBy: length)
        if d < 0 { d += length }
        let r = radius
        let corners = [CGPoint(x: rect.maxX - r, y: rect.minY + r), CGPoint(x: rect.maxX - r, y: rect.maxY - r), CGPoint(x: rect.minX + r, y: rect.maxY - r), CGPoint(x: rect.minX + r, y: rect.minY + r)]
        let starts = [CGPoint(x: rect.minX + r, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY + r), CGPoint(x: rect.maxX - r, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY - r)]
        let directions: [CGFloat] = [0, .pi / 2, .pi, .pi * 3 / 2]
        for side in 0..<4 {
            let straight = segments[side * 2]
            if d <= straight {
                let a = directions[side]
                return (CGPoint(x: starts[side].x + cos(a) * d, y: starts[side].y + sin(a) * d), a)
            }
            d -= straight
            let arc = segments[side * 2 + 1]
            if d <= arc || side == 3 {
                let swept = r > 0 ? min(d, arc) / r : 0
                let a = directions[side] + swept
                let c = corners[side]
                return (CGPoint(x: c.x + r * sin(a), y: c.y - r * cos(a)), a)
            }
            d -= arc
        }
        return (starts[0], 0)
    }
}

final class TextPathLetters {
    struct Cluster {
        let layer: CALayer
        let distance: CGFloat
        var copy: Int = 0
    }

    let container: CALayer
    let clusters: [Cluster]
    private let boxSerial: UInt64
    private let color: CGColor
    private let size: CGSize
    private let scale: CGFloat
    private(set) var placed: LoomTextPathSpec?
    private var animatedFrom: CFTimeInterval?
    private(set) var carried: CGFloat = 0
    private let layout: (centered: Bool, copies: Int, tracking: CGFloat)

    func builtFor(_ spec: LoomTextPathSpec) -> Bool {
        layout.centered == spec.centered && layout.copies == spec.copies && layout.tracking == spec.tracking
    }

    static let maxClusters = 2000
    static let animationKey = "loom.alongPath"

    init?(box: TextBox, spec: LoomTextPathSpec, color: CGColor, bounds: CGRect, scale rawScale: CGFloat, inset: Insets, align: Align, space: CGColorSpace) {
        guard let atlas = LoomGlyphAtlas.make(box: box, color: color, bounds: bounds, scale: rawScale, inset: inset, align: align, space: space, limit: TextPathLetters.maxClusters) else { return nil }
        let layerScale = max(1, rawScale)
        let pens = TextPathLetters.pens(box)
        let container = LetterLayer()
        container.frame = bounds
        container.contentsScale = layerScale
        var clusters: [Cluster] = []
        clusters.reserveCapacity(atlas.glyphs.count)
        let lineBox = box.lines.isEmpty ? 0 : box.size.height / CGFloat(box.lines.count)
        let ordered = pens.sorted { ($0.value.lineStart + $0.value.x, $0.key.location) < ($1.value.lineStart + $1.value.x, $1.key.location) }
        var rank: [PenKey: Int] = [:]
        for (k, pen) in ordered.enumerated() { rank[pen.key] = k }
        for copy in 0..<spec.copies {
            for g in atlas.glyphs {
                let key = PenKey(line: g.line, location: g.location)
                guard let pen = pens[key], g.frame.width > 0, g.frame.height > 0 else { continue }
                let o = box.origins[g.line]
                let y = spec.centered ? atlas.at.y + CGFloat(g.line) * lineBox + lineBox / 2 : atlas.at.y + o.y
                let centre = CGPoint(x: atlas.at.x + o.x + pen.x + pen.advance / 2, y: y)
                let l = LetterLayer()
                l.contents = atlas.image
                l.contentsScale = layerScale
                l.contentsRect = g.cell
                l.bounds = CGRect(origin: .zero, size: g.frame.size)
                l.anchorPoint = CGPoint(x: (centre.x - g.frame.minX) / g.frame.width, y: (centre.y - g.frame.minY) / g.frame.height)
                l.position = centre
                container.addSublayer(l)
                let tracked = pen.lineStart + pen.x + pen.advance / 2 + spec.tracking * (CGFloat(rank[key] ?? 0) + 0.5)
                clusters.append(Cluster(layer: l, distance: tracked, copy: copy))
            }
        }
        layout = (spec.centered, spec.copies, spec.tracking)
        self.container = container
        self.clusters = clusters
        boxSerial = box.serial
        self.color = color
        size = bounds.size
        scale = rawScale
    }

    func matches(_ box: TextBox, _ color: CGColor, _ size: CGSize, _ scale: CGFloat) -> Bool {
        boxSerial == box.serial && size == self.size && scale == self.scale && CFEqual(color, self.color)
    }

    struct PenKey: Hashable {
        let line: Int
        let location: Int
    }

    struct Pen {
        let x: CGFloat
        let advance: CGFloat
        let lineStart: CGFloat
    }

    static func pens(_ box: TextBox) -> [PenKey: Pen] {
        let string = box.string
        var out: [PenKey: Pen] = [:]
        var lineStart: CGFloat = 0
        for (li, line) in box.lines.enumerated() {
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let n = CTRunGetGlyphCount(run)
                guard n > 0 else { continue }
                var indices = [CFIndex](repeating: 0, count: n)
                var positions = [CGPoint](repeating: .zero, count: n)
                var advances = [CGSize](repeating: .zero, count: n)
                CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
                CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
                CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
                var g = 0
                while g < n {
                    let i = indices[g]
                    let cluster = i >= 0 && i < string.length ? string.rangeOfComposedCharacterSequence(at: i) : NSRange(location: i, length: 1)
                    var e = g + 1
                    while e < n, NSLocationInRange(indices[e], cluster) { e += 1 }
                    var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
                    for k in g..<e {
                        minX = min(minX, positions[k].x)
                        maxX = max(maxX, positions[k].x + advances[k].width)
                    }
                    out[PenKey(line: li, location: cluster.location)] = Pen(x: minX, advance: max(0, maxX - minX), lineStart: lineStart)
                    g = e
                }
            }
            lineStart += CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        return out
    }

    func travelled(_ spec: LoomTextPathSpec) -> CGFloat? {
        guard placed == spec, spec.speed > 0, let from = animatedFrom else { return nil }
        return carried + CGFloat(container.convertTime(CACurrentMediaTime(), from: nil) - from) * spec.speed
    }

    func place(_ spec: LoomTextPathSpec, bounds: CGRect, animate: Bool, carried: CGFloat = 0) {
        let path = LoomRoundedRectPath(rect: spec.rect ?? CGRect(origin: .zero, size: bounds.size), radius: spec.radius)
        let moving = animate && spec.speed > 0 && path.length > 0
        guard placed != spec else { return }
        placed = spec
        self.carried = moving ? carried.truncatingRemainder(dividingBy: max(1, path.length)) : 0
        animatedFrom = nil
        let spacing = path.length / CGFloat(spec.copies)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for c in clusters {
            let at = TextPathLetters.point(path, c.distance + spec.offset + self.carried + CGFloat(c.copy) * spacing, inset: spec.inset)
            c.layer.position = at.point
            c.layer.transform = CATransform3DMakeRotation(at.angle, 0, 0, 1)
            c.layer.removeAnimation(forKey: TextPathLetters.animationKey)
            c.layer.removeAnimation(forKey: TextPathLetters.animationKey + ".rotation")
        }
        if moving {
            let steps = max(8, min(4096, Int((path.length / 2).rounded(.up))))
            var points: [NSValue] = []
            var angles: [NSNumber] = []
            var times: [NSNumber] = []
            points.reserveCapacity(steps + 1)
            angles.reserveCapacity(steps + 1)
            times.reserveCapacity(steps + 1)
            var unwrapped: CGFloat = 0
            var previous: CGFloat?
            for k in 0...steps {
                let d = path.length * CGFloat(k) / CGFloat(steps)
                let at = TextPathLetters.point(path, d, inset: spec.inset)
                if let p = previous {
                    var delta = at.angle - p
                    while delta > .pi { delta -= 2 * .pi }
                    while delta < -.pi { delta += 2 * .pi }
                    unwrapped += delta
                } else {
                    unwrapped = at.angle
                }
                previous = at.angle
                points.append(NSValue(point: at.point))
                angles.append(NSNumber(value: Double(unwrapped)))
                times.append(NSNumber(value: Double(k) / Double(steps)))
            }
            let duration = CFTimeInterval(path.length / spec.speed)
            let begin = container.convertTime(CACurrentMediaTime(), from: nil)
            animatedFrom = begin
            for c in clusters {
                var start = (c.distance + spec.offset + self.carried + CGFloat(c.copy) * spacing).truncatingRemainder(dividingBy: path.length)
                if start < 0 { start += path.length }
                let move = CAKeyframeAnimation(keyPath: "position")
                move.values = points
                move.keyTimes = times
                move.calculationMode = .linear
                let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
                turn.values = angles
                turn.keyTimes = times
                turn.calculationMode = .linear
                for a in [move, turn] {
                    a.duration = duration
                    a.repeatCount = .infinity
                    a.beginTime = begin
                    a.timeOffset = CFTimeInterval(start / spec.speed)
                    a.isRemovedOnCompletion = false
                }
                c.layer.add(move, forKey: TextPathLetters.animationKey)
                c.layer.add(turn, forKey: TextPathLetters.animationKey + ".rotation")
            }
        }
        CATransaction.commit()
    }

    static func point(_ path: LoomRoundedRectPath, _ distance: CGFloat, inset: CGFloat) -> (point: CGPoint, angle: CGFloat) {
        let at = path.point(at: distance)
        guard inset != 0 else { return at }
        return (CGPoint(x: at.point.x - sin(at.angle) * inset, y: at.point.y + cos(at.angle) * inset), at.angle)
    }

    func remove() {
        container.removeFromSuperlayer()
    }
}
