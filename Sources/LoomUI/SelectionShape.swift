import CoreGraphics
import Foundation

public enum LoomSelectionShape {
    public static func radius(lineHeight: CGFloat) -> CGFloat {
        guard lineHeight.isFinite, lineHeight > 0 else { return 0 }
        return min(lineHeight * 0.25, lineHeight / 2)
    }

    public static func groups(_ rects: [CGRect], minWidth: CGFloat = 2) -> [[CGRect]] {
        let sorted = rects.compactMap { r -> CGRect? in
            var s = r.standardized
            guard !s.isNull, s.minX.isFinite, s.minY.isFinite, s.maxX.isFinite, s.maxY.isFinite, s.height > 0 else { return nil }
            if s.width < minWidth { s.size.width = minWidth }
            return s
        }.sorted { $0.midY < $1.midY }
        var groups: [[CGRect]] = []
        for r in sorted {
            var r = r
            if var a = groups.last?.last, r.minY - a.maxY <= min(a.height, r.height) * 0.5,
               r.minX < a.maxX, r.maxX > a.minX, r.midY > a.midY {
                let m = min(max((a.maxY + r.minY) / 2, a.midY), r.midY)
                a.size.height = m - a.minY
                r.size.height = r.maxY - m
                r.origin.y = m
                let index = groups.count - 1
                let line = groups[index].count - 1
                groups[index][line] = a
                groups[index].append(r)
            } else {
                groups.append([r])
            }
        }
        return groups
    }

    static func outline(_ group: [CGRect]) -> [CGPoint] {
        var raw: [CGPoint] = []
        raw.reserveCapacity(group.count * 4)
        for r in group {
            raw.append(CGPoint(x: r.maxX, y: r.minY))
            raw.append(CGPoint(x: r.maxX, y: r.maxY))
        }
        for r in group.reversed() {
            raw.append(CGPoint(x: r.minX, y: r.maxY))
            raw.append(CGPoint(x: r.minX, y: r.minY))
        }
        var points: [CGPoint] = []
        for p in raw where points.last.map({ abs($0.x - p.x) > 0.001 || abs($0.y - p.y) > 0.001 }) ?? true {
            points.append(p)
        }
        if points.count > 1, let f = points.first, let l = points.last, abs(f.x - l.x) <= 0.001, abs(f.y - l.y) <= 0.001 {
            points.removeLast()
        }
        var changed = true
        while changed, points.count > 3 {
            changed = false
            var i = 0
            while i < points.count, points.count > 3 {
                let a = points[(i + points.count - 1) % points.count], b = points[i], c = points[(i + 1) % points.count]
                let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
                if abs(cross) <= 0.0001 {
                    points.remove(at: i)
                    changed = true
                } else {
                    i += 1
                }
            }
        }
        return points
    }

    public static func path(_ rects: [CGRect], radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for group in groups(rects) {
            append(outline(group), outerRadius: radius, innerRadius: radius, to: path)
        }
        return path
    }

    public static func lineRects(_ lines: [(frame: CGRect, flush: CGFloat)], width: CGFloat, join: CGFloat,
                                 padding: (side: CGFloat, top: CGFloat, bottom: CGFloat) = (0, 0, 0)) -> [CGRect] {
        var spans = lines.map { $0.frame.width }
        for index in lines.indices.sorted(by: { spans[$0] > spans[$1] }) {
            let span = spans[index]
            for other in [index - 1, index + 1] where spans.indices.contains(other) && span > spans[other] && span - spans[other] < join {
                spans[other] = span
            }
        }
        return zip(lines, spans).map { line, span in
            let centered = line.flush == 0.5
            let x = centered ? floor((width - span) / 2) : (line.flush == 1 ? width - span : line.frame.minX) - padding.side
            return CGRect(x: x, y: line.frame.minY - padding.top, width: span + padding.side * (centered ? 4 : 2),
                          height: line.frame.height + padding.top + padding.bottom)
        }
    }

    public static func blockImage(_ rects: [CGRect], color: CGColor, scale: CGFloat, space: CGColorSpace,
                                  outerRadius: CGFloat, innerRadius: CGFloat, flipped: Bool) -> (origin: CGPoint, image: CGImage)? {
        let frame = rects.reduce(CGRect.null) { $0.union($1) }
        guard !frame.isEmpty else { return nil }
        return LoomRaster.image(in: frame, scale: scale, flipped: flipped, space: space) {
            fillBlock(rects, color: color, outerRadius: outerRadius, innerRadius: innerRadius, in: $0)
        }.map { (frame.origin, $0) }
    }

    public static func fillBlock(_ rects: [CGRect], color: CGColor, outerRadius: CGFloat, innerRadius: CGFloat, in context: CGContext) {
        guard !rects.isEmpty, outerRadius.isFinite, innerRadius.isFinite else { return }
        context.saveGState()
        context.clip(to: rects.reduce(CGRect.null) { $0.union($1) })
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setBlendMode(.copy)
        context.setFillColor(color)
        for rect in rects { context.fill(rect) }
        let clear = CGColor(gray: 0, alpha: 0)
        for (index, rect) in rects.enumerated() {
            let before = index > 0 ? rects[index - 1] : nil
            let after = index + 1 < rects.count ? rects[index + 1] : nil
            let gap = if let before, let after { min(innerRadius, floor((after.minY - before.maxY) / 2)) } else { innerRadius }
            for corner in 0..<4 {
                let left = corner.isMultiple(of: 2), top = corner < 2
                let x = left ? rect.minX : rect.maxX, y = top ? rect.minY : rect.maxY
                let dy: CGFloat = top ? 1 : -1
                let dx: CGFloat = left ? 1 : -1
                if let neighbor = top ? before : after, neighbor.contains(CGPoint(x: left ? x : x - 1, y: y)) {
                    let difference = left && top ? rect.minX - neighbor.minX : rect.maxX - neighbor.maxX
                    guard abs(difference) >= innerRadius, gap > 0 else { continue }
                    let center = CGPoint(x: x - dx * gap, y: (top ? neighbor.maxY : neighbor.minY) + dy * gap)
                    context.setFillColor(color)
                    context.fill(CGRect(x: center.x, y: center.y, width: dx * gap, height: -dy * gap).standardized)
                    context.setFillColor(clear)
                    context.fillEllipse(in: CGRect(origin: center, size: .zero).insetBy(dx: -gap, dy: -gap))
                } else if outerRadius > 0 {
                    let center = CGPoint(x: x + dx * outerRadius, y: y + dy * outerRadius)
                    context.clear(CGRect(x: x, y: y, width: dx * outerRadius, height: dy * outerRadius).standardized)
                    context.setFillColor(color)
                    context.fillEllipse(in: CGRect(origin: center, size: .zero).insetBy(dx: -outerRadius, dy: -outerRadius))
                }
            }
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    public static func connectedPath(_ rects: [CGRect], inset: CGFloat = 0, outerRadius: CGFloat, innerRadius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        guard inset.isFinite, outerRadius.isFinite, innerRadius.isFinite else { return path }
        for block in rects.split(whereSeparator: { $0.isEmpty }) {
            let lines = block.map { $0.insetBy(dx: -inset, dy: -inset) }.filter { !$0.isEmpty }
            for group in groups(lines, minWidth: 0) {
                append(outline(group), outerRadius: outerRadius, innerRadius: innerRadius, to: path)
            }
        }
        return path
    }

    public static func connectedImage(_ rects: [CGRect], color: CGColor, scale: CGFloat, inset: CGFloat = 0,
                                      outerRadius: CGFloat, innerRadius: CGFloat, strokeWidth: CGFloat = 0,
                                      flipped: Bool = true) -> (origin: CGPoint, image: CGImage)? {
        guard strokeWidth.isFinite, strokeWidth >= 0 else { return nil }
        let path = connectedPath(rects, inset: inset, outerRadius: outerRadius, innerRadius: innerRadius)
        guard !path.isEmpty else { return nil }
        let frame = path.boundingBoxOfPath.insetBy(dx: -strokeWidth / 2, dy: -strokeWidth / 2)
        let image = LoomRaster.image(in: frame, scale: scale, flipped: flipped) { context in
            context.addPath(path)
            if strokeWidth > 0 {
                context.setLineJoin(.round)
                context.setLineWidth(strokeWidth)
                context.setStrokeColor(color)
                context.strokePath()
            } else {
                context.setFillColor(color)
                context.fillPath()
            }
        }
        return image.map { (frame.origin, $0) }
    }

    static func append(_ points: [CGPoint], outerRadius: CGFloat, innerRadius: CGFloat, to path: CGMutablePath) {
        let n = points.count
        guard n >= 3 else { return }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }
        let last = points[n - 1], first = points[0]
        path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for i in 0..<n {
            let prev = points[(i + n - 1) % n], p = points[i], next = points[(i + 1) % n]
            let turn = (p.x - prev.x) * (next.y - p.y) - (p.y - prev.y) * (next.x - p.x)
            let radius = turn > 0 ? outerRadius : innerRadius
            let r = min(radius, distance(prev, p) / 2, distance(p, next) / 2)
            if r > 0.01 {
                path.addArc(tangent1End: p, tangent2End: next, radius: r)
            } else {
                path.addLine(to: p)
            }
        }
        path.closeSubpath()
    }

    public static func svg(_ path: CGPath, offset: CGPoint = .zero) -> String {
        var out = ""
        func f(_ v: CGFloat) -> String {
            let r = (v * 100).rounded() / 100
            return r == r.rounded() ? String(Int(r)) : String(format: "%.2f", Double(r))
        }
        func p(_ pt: CGPoint) -> String { f(pt.x + offset.x) + " " + f(pt.y + offset.y) }
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint: out += "M" + p(e.points[0]) + " "
            case .addLineToPoint: out += "L" + p(e.points[0]) + " "
            case .addQuadCurveToPoint: out += "Q" + p(e.points[0]) + " " + p(e.points[1]) + " "
            case .addCurveToPoint: out += "C" + p(e.points[0]) + " " + p(e.points[1]) + " " + p(e.points[2]) + " "
            case .closeSubpath: out += "Z "
            @unknown default: break
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
