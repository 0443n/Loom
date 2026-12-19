import AppKit
import CoreText
import LoomCore

struct TextRollSpec: Equatable {
    var pending = false
    var at: Double = 0
    var duration: Double = 0.42
    var delay: Double = 0
    var turns = 2
    var curve = LoomTiming.bezier(0.25, 0, 0.2, 1)

    init?(_ v: Value) {
        guard case let .record(r) = v else { return nil }
        pending = r["pending"]?.isTruthy ?? false
        if let a = r["at"]?.asDouble, a.isFinite, a > 0 { at = a }
        if let d = r["duration"]?.asDouble, d.isFinite { duration = max(0, min(10, d)) }
        if let d = r["delay"]?.asDouble, d.isFinite { delay = max(0, min(10, d)) }
        if let t = r["turns"]?.asDouble, t.isFinite { turns = max(0, min(5, Int(t))) }
        if let c = LoomTiming.parse(r["curve"]) { curve = c }
    }

    var timing: CAMediaTimingFunction { LoomCurve.timingFunction(curve) }
}

final class TextRoll {
    private final class Done: NSObject, CAAnimationDelegate {
        let completion: () -> Void
        init(_ completion: @escaping () -> Void) { self.completion = completion }
        func animationDidStop(_ anim: CAAnimation, finished flag: Bool) { completion() }
    }

    private struct Column {
        let cells: [CALayer]
        let steps: Int
        let height: CGFloat
    }

    static let offsetFactor: CGFloat = 0.6
    static let minScale: CGFloat = 0.3
    static let maxDigits = 32

    let container: CALayer = {
        let l = CALayer()
        l.anchorPoint = .zero
        l.actions = ["position": NSNull(), "bounds": NSNull(), "sublayers": NSNull()]
        return l
    }()
    let string: NSString
    let size: CGSize
    private var columns: [Column] = []

    init?(box: TextBox, color: CGColor, turns: Int, scale: CGFloat, space: CGColorSpace) {
        guard box.lines.count == 1, let line = box.lines.first, let origin = box.origins.first, !box.truncated else { return nil }
        let string = box.string
        var digits: [(index: Int, value: Int)] = []
        for i in 0..<string.length {
            let c = Int(string.character(at: i))
            if c >= 48, c <= 57 { digits.append((i, c - 48)) }
        }
        guard !digits.isEmpty, digits.count <= TextRoll.maxDigits else { return nil }
        self.string = string
        self.size = box.size

        let source = LoomCoreTextBackend.DigitSource(box: box, line: line, color: color)
        let contextual = box.hostRollSource != nil
        var ascent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, nil, nil)
        let window = CGRect(x: 0, y: -3, width: box.size.width, height: box.size.height + 6)
        let baseline = origin.y - window.minY
        let pen = origin.x
        let smooth = !contextual ? box.key.smooth : box.smoothFonts(at: scale)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.frame = CGRect(origin: .zero, size: box.size)
        if digits.count < string.length {
            let layer = CALayer()
            layer.frame = window
            layer.contentsScale = scale
            layer.contents = TextRoll.render(source.excluding(digits.map(\.index)), at: CGPoint(x: pen, y: baseline), size: window.size, scale: scale, space: space, smooth: smooth)
            container.addSublayer(layer)
        }
        var images: [String: CGImage] = [:]
        var prefix = 0
        for d in digits {
            prefix = min(prefix * 10 + d.value, 1_000_000)
            let steps = d.value + 10 * min(turns, prefix / 10)
            let finalAdvance = CTLineGetOffsetForStringIndex(line, d.index + 1, nil) - CTLineGetOffsetForStringIndex(line, d.index, nil)
            let (font, cacheIndex, variants) = source.variants(at: d.index, through: min(steps, 9))
            let advances = variants.map { variant -> CGFloat in
                guard contextual else {
                    return CGFloat(CTLineGetTypographicBounds(variant, nil, nil, nil))
                }
                return CTLineGetOffsetForStringIndex(variant, d.index + 1, nil) - CTLineGetOffsetForStringIndex(variant, d.index, nil)
            }
            let widest = max(finalAdvance, advances.max() ?? 0)
            let glyphMinX = pen + CTLineGetOffsetForStringIndex(line, d.index, nil)
            let center = glyphMinX + finalAdvance / 2
            let minX = floor(center - widest / 2) - 2
            let maxX = ceil(center + widest / 2) + 2
            let frame = CGRect(x: minX, y: window.minY, width: maxX - minX, height: window.height)
            let mid = baseline - (font.map { CTFontGetCapHeight($0) } ?? ascent / 2) / 2
            let height = font.map { CTFontGetAscent($0) + CTFontGetDescent($0) } ?? window.height
            var cells: [CALayer] = []
            cells.reserveCapacity(steps + 1)
            for step in 0...steps {
                let value = step % 10
                let paintX = !contextual ? glyphMinX : pen
                let x = paintX - minX + (finalAdvance - advances[value]) / 2
                let key = "\(value)|\(cacheIndex)|\(x)|\(frame.width)"
                let image: CGImage?
                if let cached = images[key] {
                    image = cached
                } else {
                    image = TextRoll.render(variants[value], at: CGPoint(x: x, y: baseline), size: frame.size, scale: scale, space: space, smooth: smooth)
                    images[key] = image
                }
                let cell = CALayer()
                cell.contentsScale = scale
                cell.anchorPoint = CGPoint(x: (center - minX) / frame.width, y: mid / frame.height)
                cell.frame = frame
                cell.contents = image
                cell.opacity = step == 0 ? 1 : 0
                container.addSublayer(cell)
                cells.append(cell)
            }
            if steps > 0 { columns.append(Column(cells: cells, steps: steps, height: height)) }
        }
        CATransaction.commit()
    }

    static func render(_ line: CTLine, at position: CGPoint, size: CGSize, scale: CGFloat, space: CGColorSpace, smooth: Bool) -> CGImage? {
        let pw = Int((size.width * scale).rounded(.up)), ph = Int((size.height * scale).rounded(.up))
        guard pw > 0, ph > 0, pw <= LoomRuntimeLimits.bitmapSide, ph <= LoomRuntimeLimits.bitmapSide, let bitmap = LoomBitmap(width: pw, height: ph, space: space) else { return nil }
        let ctx = bitmap.context
        ctx.scaleBy(x: scale, y: scale)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSmoothing(smooth)
        ctx.setShouldSmoothFonts(smooth)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: position.x, y: size.height - position.y)
        CTLineDraw(line, ctx)
        return bitmap.makeImage()
    }

    @inline(__always)
    static func morph(_ distance: CGFloat, height: CGFloat) -> (CATransform3D, Float) {
        let amount = min(1, abs(distance))
        let offset = max(-1, min(1, distance)) * height * offsetFactor
        let scale = 1 - (1 - minScale) * amount
        return (CATransform3DScale(CATransform3DMakeTranslation(0, offset, 0), scale, scale, 1), Float(1 - amount))
    }

    static func progress(_ x: Double, _ timing: CAMediaTimingFunction) -> Double {
        var p1: [Float] = [0, 0]
        var p2: [Float] = [0, 0]
        timing.getControlPoint(at: 1, values: &p1)
        timing.getControlPoint(at: 2, values: &p2)
        let x1 = Double(p1[0]), y1 = Double(p1[1]), x2 = Double(p2[0]), y2 = Double(p2[1])
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        let target = max(0, min(1, x))
        var low = 0.0, high = 1.0, t = target
        for _ in 0..<32 {
            let value = bezier(t, x1, x2)
            if abs(value - target) < 1e-6 { break }
            if value < target { low = t } else { high = t }
            t = (low + high) / 2
        }
        return bezier(t, y1, y2)
    }

    func play(at start: CFTimeInterval, duration: Double, timing: CAMediaTimingFunction, completion: @escaping () -> Void) {
        guard duration > 0 else {
            completion()
            return
        }
        let samples = max(2, Int(ceil(duration * 120)))
        let progress = (0...samples).map { TextRoll.progress(Double($0) / Double(samples), timing) }
        let begin = container.convertTime(start, from: nil)
        var first = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for column in columns {
            for (step, cell) in column.cells.enumerated() {
                let morphs = progress.map { TextRoll.morph(CGFloat(step) - CGFloat($0) * CGFloat(column.steps), height: column.height) }
                guard morphs.contains(where: { $0.1 > 0 }) else { continue }
                let transform = CAKeyframeAnimation(keyPath: "transform")
                transform.values = morphs.map { NSValue(caTransform3D: $0.0) }
                let opacity = CAKeyframeAnimation(keyPath: "opacity")
                opacity.values = morphs.map { NSNumber(value: $0.1) }
                for a in [transform, opacity] {
                    a.duration = duration
                    a.calculationMode = .linear
                    a.beginTime = begin
                    a.fillMode = .both
                    a.isRemovedOnCompletion = false
                }
                if first {
                    first = false
                    opacity.delegate = Done(completion)
                }
                cell.add(transform, forKey: "rollTransform")
                cell.add(opacity, forKey: "rollOpacity")
            }
        }
        CATransaction.commit()
        if first { completion() }
    }

    func remove() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.removeFromSuperlayer()
        CATransaction.commit()
    }
}
