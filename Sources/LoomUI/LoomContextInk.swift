import AppKit
import LoomCore

public final class LoomContextInk {
    private enum Mask {
        case none
        case alpha([Paint])
    }

    private struct Gradient {
        enum Axis {
            case linear(CGPoint, CGPoint)
            case radial(CGPoint, CGSize)
        }

        let shape: Shape
        let gradient: CGGradient
        let axis: Axis

        func draw(in context: CGContext) {
            context.saveGState()
            shape.addClip(in: context)
            switch axis {
            case let .linear(start, end):
                context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            case let .radial(center, radii):
                if radii.width > 0, radii.height > 0 {
                    context.translateBy(x: center.x, y: center.y)
                    context.scaleBy(x: radii.width, y: radii.height)
                    context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
                }
            }
            context.restoreGState()
        }
    }

    private struct Picture {
        let bounds: CGRect
        let mode: String
        let imageScale: CGFloat
        let clip: Shape?
        let image: (CGFloat) -> CGImage?

        func draw(in context: CGContext) {
            let device = context.userSpaceToDeviceSpaceTransform
            let scale = max(1, (max(hypot(device.a, device.b), hypot(device.c, device.d)) * 4).rounded(.up) / 4)
            guard let image = image(scale), image.width > 0, image.height > 0 else { return }
            let size = CGSize(width: image.width, height: image.height)
            let rect: CGRect
            switch mode {
            case "stretch", "resize":
                rect = bounds
            case "center":
                let natural = CGSize(width: size.width / imageScale, height: size.height / imageScale)
                rect = CGRect(x: bounds.midX - natural.width / 2, y: bounds.midY - natural.height / 2, width: natural.width, height: natural.height)
            default:
                let fill = mode == "fill" || mode == "aspectFill"
                let k = fill ? max(bounds.width / size.width, bounds.height / size.height) : min(bounds.width / size.width, bounds.height / size.height)
                let drawn = CGSize(width: size.width * k, height: size.height * k)
                rect = CGRect(x: bounds.midX - drawn.width / 2, y: bounds.midY - drawn.height / 2, width: drawn.width, height: drawn.height)
            }
            context.saveGState()
            if let clip {
                clip.addClip(in: context)
            }
            context.interpolationQuality = .high
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(origin: .zero, size: rect.size))
            context.restoreGState()
        }
    }

    private indirect enum Paint {
        case fill(Shape, NSColor)
        case stroke(CGRect, CGPath, NSColor, CGFloat)
        case vector(Vector)
        case text(NSAttributedString, CGRect)
        case clip(Shape, [Paint])
        case gradient(Gradient)
        case picture(Picture)
        case masked(CGRect, [Paint], [Paint])
        case transformed(CGAffineTransform, CGRect, [Paint])

        var bounds: CGRect {
            switch self {
            case let .fill(shape, _), let .clip(shape, _): return shape.bounds
            case let .stroke(bounds, _, _, _), let .text(_, bounds), let .masked(bounds, _, _), let .transformed(_, bounds, _): return bounds
            case let .vector(vector): return vector.bounds
            case let .gradient(gradient): return gradient.shape.bounds
            case let .picture(picture): return picture.clip?.bounds ?? picture.bounds
            }
        }

        func draw(in context: CGContext, dirtyRect: CGRect) {
            guard bounds.intersects(dirtyRect) else { return }
            switch self {
            case let .fill(shape, color):
                color.setFill()
                shape.fill(in: context)
            case let .stroke(_, path, color, width):
                context.saveGState()
                context.setFlatness(NSBezierPath.defaultFlatness)
                context.setLineWidth(width)
                context.setLineJoin(.miter)
                context.setLineCap(.butt)
                context.setMiterLimit(10)
                context.setLineDash(phase: 0, lengths: [])
                color.setStroke()
                context.beginPath()
                context.addPath(path)
                context.strokePath()
                context.restoreGState()
            case let .vector(vector):
                vector.draw(in: context)
            case let .text(text, rect):
                text.draw(at: rect.origin)
            case let .clip(shape, children):
                context.saveGState()
                shape.addClip(in: context)
                for child in children { child.draw(in: context, dirtyRect: dirtyRect) }
                context.restoreGState()
            case let .gradient(gradient):
                gradient.draw(in: context)
            case let .picture(picture):
                picture.draw(in: context)
            case let .masked(bounds, content, mask):
                context.saveGState()
                context.clip(to: bounds)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                for op in content { op.draw(in: context, dirtyRect: dirtyRect) }
                context.setBlendMode(.destinationIn)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                for op in mask { op.draw(in: context, dirtyRect: bounds) }
                context.endTransparencyLayer()
                context.endTransparencyLayer()
                context.restoreGState()
            case let .transformed(transform, _, content):
                context.saveGState()
                context.concatenate(transform)
                let local = dirtyRect.applying(transform.inverted())
                for op in content { op.draw(in: context, dirtyRect: local) }
                context.restoreGState()
            }
        }
    }

    private struct Vector {
        let bounds: CGRect
        let path: CGPath
        let fill: CGColor?
        let stroke: CGColor?
        let width: CGFloat
        let lineCap: CGLineCap
        let lineJoin: CGLineJoin
        let fillRule: CGPathFillRule

        func draw(in context: CGContext) {
            context.saveGState()
            context.beginPath()
            context.addPath(path)
            if let fill { context.setFillColor(fill) }
            if let stroke {
                context.setStrokeColor(stroke)
                context.setLineWidth(width)
                context.setLineCap(lineCap)
                context.setLineJoin(lineJoin)
                context.setMiterLimit(10)
                context.setLineDash(phase: 0, lengths: [])
            }
            let evenOdd = fillRule == .evenOdd
            switch (fill, stroke) {
            case (.some, .some): context.drawPath(using: evenOdd ? .eoFillStroke : .fillStroke)
            case (.some, .none): context.fillPath(using: fillRule)
            case (.none, .some): context.strokePath()
            case (.none, .none): break
            }
            context.restoreGState()
        }
    }

    private struct Shape {
        let bounds: CGRect
        let path: NSBezierPath?
        let outline: CGPath?

        init(_ frame: CGRect, radius: CGFloat, ellipse: Bool, corners: Value = .null) {
            bounds = frame
            if ellipse {
                path = NSBezierPath(ovalIn: frame)
                outline = nil
            } else if let radii = LoomCornerRadii(corners, fallback: radius), !radii.continuous, !radii.drawn, !radii.masked, Set([radii.topLeading, radii.topTrailing, radii.bottomLeading, radii.bottomTrailing]).count > 1 {
                path = nil
                outline = radii.path(frame)
            } else {
                path = radius > 0 ? NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius) : nil
                outline = nil
            }
        }

        func fill(in context: CGContext) {
            if let outline {
                context.saveGState()
                context.setFlatness(NSBezierPath.defaultFlatness)
                context.beginPath()
                context.addPath(outline)
                context.fillPath()
                context.restoreGState()
            } else if let path {
                path.fill()
            } else {
                context.fill(bounds)
            }
        }

        func addClip(in context: CGContext) {
            if let outline {
                context.setFlatness(NSBezierPath.defaultFlatness)
                context.beginPath()
                context.addPath(outline)
                context.clip()
            } else if let path {
                path.addClip()
            } else {
                context.clip(to: bounds)
            }
        }
    }

    final class DisplayList {
        private var operations: [Paint]?

        func prepare(root: Element, theme: LoomTheme, fonts: [String: NSFont] = [:]) {
            prepare(root: root, theme: theme, font: { spec in spec.style.flatMap { fonts[$0] } })
        }

        func prepare(root: Element, theme: LoomTheme, font: @escaping (FontSpec) -> NSFont?) {
            operations = LoomContextInk.paint(root, origin: .zero, theme: theme, fonts: font)
        }

        @discardableResult
        func draw(in context: CGContext, dirtyRect: CGRect, flipped: Bool? = nil) -> Bool {
            guard let operations else { return false }
            return LoomContextInk.drawing(in: context, flipped: flipped) {
                for op in operations { op.draw(in: context, dirtyRect: dirtyRect) }
            }
        }
    }

    static func drawing(in context: CGContext, flipped: Bool?, _ body: () -> Void) -> Bool {
        if NSGraphicsContext.current?.cgContext === context {
            body()
            return true
        }
        guard let flipped else { return false }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: flipped)
        body()
        return true
    }

    private let runtime: LoomRuntime
    private let textSystem = TextSystem(theme: .light)
    private lazy var layout = LayoutEngine(measurer: textSystem)
    private let displayList = DisplayList()

    public init(document: Document) {
        runtime = LoomRuntime(document: document, libraries: .standard, trust: .app)
        layout.fractionalFrames = true
    }

    public func prepare(state: [String: Value], size: CGSize, theme: LoomTheme) {
        prepare(state: state, size: size, theme: theme, fonts: [:])
    }

    public func prepare(state: [String: Value], size: CGSize, theme: LoomTheme, fonts: [String: NSFont]) {
        for (name, value) in state { runtime.set(name, value) }
        _ = runtime.flush()
        var resolved = theme
        if !fonts.isEmpty { resolved.nativeFonts.merge(fonts) { _, override in override } }
        let refonts = !textSystem.theme.sameFonts(resolved)
        textSystem.theme = resolved
        if refonts {
            textSystem.reset()
            runtime.invalidateAllLayout()
        }
        layout.layout(runtime.root, in: size)
        let textSystem = textSystem
        displayList.prepare(root: runtime.root, theme: resolved, font: { textSystem.cachedFont($0) })
    }

    @discardableResult
    public func draw(in context: CGContext, dirtyRect: CGRect) -> Bool {
        displayList.draw(in: context, dirtyRect: dirtyRect)
    }

    @discardableResult
    public func draw(in context: CGContext, dirtyRect: CGRect, flipped: Bool) -> Bool {
        displayList.draw(in: context, dirtyRect: dirtyRect, flipped: flipped)
    }

    private static func paint(_ element: Element, origin: CGPoint, theme: LoomTheme, fonts: (FontSpec) -> NSFont?) -> [Paint]? {
        let style = element.style
        if style.hidden { return [] }
        guard style.rotation != 0 else { return unrotated(element, origin: origin, theme: theme, fonts: fonts) }
        guard style.flipsForRightToLeft == false, let content = unrotated(element, origin: origin, theme: theme, fonts: fonts) else { return nil }
        guard !content.isEmpty else { return [] }
        let frame = element.frame.offsetBy(dx: origin.x + style.offsetX, dy: origin.y + style.offsetY)
        let unit = Renderer.anchorPoint(element)
        let anchor = CGPoint(x: frame.minX + frame.width * unit.x, y: frame.minY + frame.height * unit.y)
        let turn = CGAffineTransform(translationX: anchor.x, y: anchor.y).rotated(by: style.rotation * .pi / 180).translatedBy(x: -anchor.x, y: -anchor.y)
        let bounds = content.dropFirst().reduce(content[0].bounds) { $0.union($1.bounds) }.applying(turn)
        return [.transformed(turn, bounds, content)]
    }

    private static func unrotated(_ element: Element, origin: CGPoint, theme: LoomTheme, fonts: (FontSpec) -> NSFont?) -> [Paint]? {
        let style = element.style
        guard style.opacity == 1,
              style.rotation3D == .null, style.scaleX == 1, style.scaleY == 1, style.scale == 1,
              style.shadow == 0, style.shadowStyle == .null, style.shader == .null else { return nil }
        if element.kind.isTransparent {
            guard style.gradient == .null, style.mask == .null else { return nil }
            return children(element, origin: origin, theme: theme, fonts: fonts)
        }
        let frame = element.frame.offsetBy(dx: origin.x + style.offsetX, dy: origin.y + style.offsetY)
        guard style.mask != .null else { return unmasked(element, frame: frame, theme: theme, fonts: fonts) }
        guard !style.preventsCapture, let content = unmasked(element, frame: frame, theme: theme, fonts: fonts),
              let mask = mask(element, frame: frame, theme: theme, fonts: fonts) else { return nil }
        switch mask {
        case .none: return content
        case let .alpha(paints): return content.isEmpty || paints.isEmpty ? [] : [.masked(frame, content, paints)]
        }
    }

    private static func mask(_ element: Element, frame bounds: CGRect, theme: LoomTheme, fonts: (FontSpec) -> NSFont?) -> Mask? {
        let mask = element.style.mask
        let black = NSColor.black
        let shape: String
        switch mask {
        case .string("content"):
            var operations: [Paint] = []
            for child in element.children where child.style.maskContent {
                guard let childPaint = paint(child, origin: bounds.origin, theme: theme, fonts: fonts) else { return nil }
                operations.append(contentsOf: childPaint)
            }
            return .alpha(operations)
        case LoomRasterSpace.group, LoomRasterSpace.thumb, .string("shimmer"), .string("pending"), .string("thinking"):
            return nil
        case let .string(name): shape = name
        case let .record(r):
            if let data = r["path"]?.asString {
                guard let source = LoomEffects.path(data) else { return Mask.none }
                var transform = CGAffineTransform(translationX: bounds.minX, y: bounds.minY)
                let outline = LoomEffects.outline(r)
                guard let path = (outline?.path(around: source) ?? source).copy(using: &transform) else { return nil }
                let width = outline == nil ? max(0, LoomEffects.number(r["stroke"]) ?? 0) : 0
                let cap = LoomSurfaceValues.lineCap(r["cap"]?.asString ?? "")
                let join = LoomSurfaceValues.lineJoin(r["join"]?.asString ?? "")
                let lineCap: CGLineCap = cap == .round ? .round : cap == .square ? .square : .butt
                let lineJoin: CGLineJoin = join == .round ? .round : join == .bevel ? .bevel : .miter
                return .alpha([.vector(Vector(bounds: bounds, path: path, fill: width > 0 ? nil : black.cgColor, stroke: width > 0 ? black.cgColor : nil,
                                       width: width, lineCap: lineCap, lineJoin: lineJoin,
                                       fillRule: r["fillRule"]?.asString == "evenOdd" ? .evenOdd : .winding))])
            }
            if let name = r["image"]?.text {
                guard r["slice"] == nil else { return nil }
                guard let image = theme.images?(name) else { return Mask.none }
                return .alpha([.picture(Picture(bounds: bounds, mode: "", imageScale: 1, clip: nil, image: { _ in image }))])
            }
            shape = r["value"]?.text ?? ""
        default: return Mask.none
        }
        switch shape {
        case "circle":
            let side = min(bounds.width, bounds.height)
            return .alpha([.fill(Shape(CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side), radius: 0, ellipse: true), black)])
        case "capsule":
            return .alpha([.fill(Shape(bounds, radius: min(bounds.width, bounds.height) / 2, ellipse: false), black)])
        default:
            return Mask.none
        }
    }

    private static func unmasked(_ element: Element, frame: CGRect, theme: LoomTheme, fonts: (FontSpec) -> NSFont?) -> [Paint]? {
        let style = element.style
        if element.kind == .image {
            return image(element, frame: frame, theme: theme)
        }
        if !style.pathData.isEmpty {
            guard element.children.isEmpty, !style.clip, style.gradient == .null else { return nil }
            return vector(frame, style: style, theme: theme)
        }
        if element.kind == .text {
            guard style.gradient == .null, element.children.isEmpty, !style.clip, style.background == nil, style.borderWidth == 0,
                  let font = fonts(element.effectiveFont),
                  let color = NSColor(cgColor: theme.color(style.foreground, default: "text")) else { return nil }
            let text = NSAttributedString(string: style.text, attributes: [.font: font, .foregroundColor: color])
            return [.text(text, CGRect(origin: frame.origin, size: text.size()))]
        }
        switch element.kind {
        case .rect, .circle, .zstack, .vstack, .hstack, .spacer: break
        default: return nil
        }
        let ellipse = element.kind == .circle
        let shape = Shape(frame, radius: style.cornerRadius, ellipse: ellipse, corners: style.corners)
        guard let content = children(element, origin: frame.origin, theme: theme, fonts: fonts) else { return nil }
        var operations: [Paint] = []
        if style.gradient != .null {
            guard let gradient = gradient(style.gradient, shape: shape, theme: theme) else { return nil }
            operations.append(.gradient(gradient))
        } else if let color = theme.colorOrNil(style.background ?? (element.kind == .rect || ellipse ? style.foreground : nil)),
                  let resolved = NSColor(cgColor: color) {
            operations.append(.fill(shape, resolved))
        }
        if !content.isEmpty {
            if style.clip {
                operations.append(.clip(shape, content))
            } else {
                operations.append(contentsOf: content)
            }
        }
        if style.borderWidth > 0 {
            guard element.kind == .rect, style.borderSides == .null, style.dash == .null,
                  let stroke = border(frame, style: style, theme: theme) else { return nil }
            operations.append(stroke)
        }
        return operations
    }

    private static func gradient(_ value: Value, shape: Shape, theme: LoomTheme) -> Gradient? {
        guard case let .record(g) = value, case let .list(items)? = g["colors"], !items.isEmpty,
              (g["space"]?.asString ?? "").isEmpty else { return nil }
        let type = g["type"]?.text ?? "linear"
        guard type == "linear" || type == "radial" else { return nil }
        let resolved = items.map { theme.color(ColorRef($0), default: "clear") }
        let colors = resolved.count == 1 ? [resolved[0], resolved[0]] : resolved
        var locations: [CGFloat]?
        if case let .list(stops)? = g["stops"] ?? g["locations"], stops.count == items.count, items.count > 1 {
            locations = stops.map { CGFloat($0.asDouble ?? 0) }
        }
        guard let made = CGGradient(colorsSpace: LoomRasterSpace.sRGB, colors: colors as CFArray, locations: locations) else { return nil }
        let box = shape.bounds
        func point(_ unit: CGPoint) -> CGPoint { CGPoint(x: box.minX + unit.x * box.width, y: box.minY + unit.y * box.height) }
        if type == "radial" {
            return Gradient(shape: shape, gradient: made, axis: .radial(CGPoint(x: box.midX, y: box.midY), CGSize(width: box.width / 2, height: box.height / 2)))
        }
        let start: CGPoint, end: CGPoint
        if let a = LoomEffects.unitPoint(g["start"]), let b = LoomEffects.unitPoint(g["end"]) {
            (start, end) = (a, b)
        } else {
            (start, end) = LoomEffects.gradientPoints(angle: LoomEffects.number(g["angle"]) ?? 90)
        }
        return Gradient(shape: shape, gradient: made, axis: .linear(point(start), point(end)))
    }

    private static func image(_ element: Element, frame: CGRect, theme: LoomTheme) -> [Paint]? {
        let style = element.style
        let mode = style.contentMode
        guard element.children.isEmpty, style.gradient == .null, style.borderWidth == 0, style.checkmark.isEmpty,
              !mode.hasPrefix("slice"), !mode.hasPrefix("nine"), !mode.hasPrefix("viewport") else { return nil }
        let shape = Shape(frame, radius: style.cornerRadius, ellipse: false, corners: style.corners)
        var operations: [Paint] = []
        if let color = theme.colorOrNil(style.background), let resolved = NSColor(cgColor: color) { operations.append(.fill(shape, resolved)) }
        guard !style.image.isEmpty, frame.width > 0, frame.height > 0 else { return operations }
        let clips = style.cornerRadius > 0 || style.clip || ImageLayer.clips(mode)
        let size = frame.size
        operations.append(.picture(Picture(bounds: frame, mode: mode, imageScale: theme.resolvedImageScale(fallback: 2), clip: clips ? shape : nil,
                                           image: { scale in ImageLayer.image(for: element, size: size, theme: theme, scale: scale) })))
        return operations
    }

    private static func vector(_ frame: CGRect, style: ElementStyle, theme: LoomTheme) -> [Paint]? {
        guard style.stroke == .null, style.dash == .null,
              let source = LoomEffects.path(style.pathData) else { return nil }
        var transform = LoomEffects.fit(source.boundingBoxOfPath, in: CGRect(origin: .zero, size: frame.size))
        transform.tx += frame.minX
        transform.ty += frame.minY
        guard let path = source.copy(using: &transform) else { return nil }
        let fill = theme.colorOrNil(style.background ?? style.foreground)
        let width = style.borderWidth
        let stroke = width > 0 ? theme.color(style.borderColor, default: "separator") : nil
        guard fill != nil || stroke != nil else { return [] }
        let lineCap: CGLineCap = style.lineCap == "round" ? .round : style.lineCap == "square" ? .square : .butt
        let lineJoin: CGLineJoin = style.lineJoin == "round" ? .round : style.lineJoin == "bevel" ? .bevel : .miter
        let bounds = stroke == nil ? path.boundingBoxOfPath
            : path.copy(strokingWithWidth: width, lineCap: lineCap, lineJoin: lineJoin, miterLimit: 10).boundingBoxOfPath
        return [.vector(Vector(bounds: bounds, path: path, fill: fill, stroke: stroke, width: width, lineCap: lineCap,
                               lineJoin: lineJoin, fillRule: style.fillRule == "evenOdd" ? .evenOdd : .winding))]
    }

    private static func border(_ frame: CGRect, style: ElementStyle, theme: LoomTheme) -> Paint? {
        let width = style.borderWidth
        let inset = width / 2
        let strokeFrame = frame.insetBy(dx: inset, dy: inset)
        guard let color = NSColor(cgColor: theme.color(style.borderColor, default: "separator")) else { return nil }
        let path: CGPath
        if let corners = LoomCornerRadii(style.corners, fallback: style.cornerRadius) {
            guard !corners.continuous, !corners.drawn, !corners.masked else { return nil }
            path = corners.path(frame, inset: inset)
        } else {
            let radius = max(0, min(style.cornerRadius - inset, min(strokeFrame.width, strokeFrame.height) / 2))
            path = radius > 0
                ? CGPath(roundedRect: strokeFrame, cornerWidth: radius, cornerHeight: radius, transform: nil)
                : CGPath(rect: strokeFrame, transform: nil)
        }
        return .stroke(frame, path, color, width)
    }

    private static func children(_ element: Element, origin: CGPoint, theme: LoomTheme, fonts: (FontSpec) -> NSFont?) -> [Paint]? {
        var operations: [Paint] = []
        for child in element.children where !child.style.maskContent {
            guard let childPaint = paint(child, origin: origin, theme: theme, fonts: fonts) else { return nil }
            operations.append(contentsOf: childPaint)
        }
        return operations
    }
}
