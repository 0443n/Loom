import AppKit
import LoomCore

public final class LoomContextInk {
    private final class GeometryMeasurer: TextMeasurer {
        func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { .zero }
        func imageSize(_ element: Element) -> CGSize { .zero }
    }

    private indirect enum Paint {
        case fill(Shape, NSColor)
        case stroke(CGRect, CGPath, NSColor, CGFloat)
        case vector(Vector)
        case text(NSAttributedString, CGRect)
        case clip(Shape, [Paint])

        var bounds: CGRect {
            switch self {
            case let .fill(shape, _), let .clip(shape, _): return shape.bounds
            case let .stroke(bounds, _, _, _), let .text(_, bounds): return bounds
            case let .vector(vector): return vector.bounds
            }
        }

        func draw(in context: CGContext, dirtyRect: CGRect) {
            guard bounds.intersects(dirtyRect) else { return }
            switch self {
            case let .fill(shape, color):
                color.setFill()
                if let path = shape.path {
                    path.fill()
                } else {
                    context.fill(shape.bounds)
                }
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
                if let path = shape.path {
                    path.addClip()
                } else {
                    context.clip(to: shape.bounds)
                }
                for child in children { child.draw(in: context, dirtyRect: dirtyRect) }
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

        init(_ frame: CGRect, radius: CGFloat, ellipse: Bool) {
            bounds = frame
            if ellipse {
                path = NSBezierPath(ovalIn: frame)
            } else {
                path = radius > 0 ? NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius) : nil
            }
        }
    }

    final class DisplayList {
        private var operations: [Paint]?

        func prepare(root: Element, theme: LoomTheme, fonts: [String: NSFont] = [:]) {
            operations = LoomContextInk.paint(root, origin: .zero, theme: theme, fonts: fonts)
        }

        @discardableResult
        func draw(in context: CGContext, dirtyRect: CGRect) -> Bool {
            guard let operations, NSGraphicsContext.current?.cgContext === context else { return false }
            for op in operations { op.draw(in: context, dirtyRect: dirtyRect) }
            return true
        }
    }

    private let runtime: LoomRuntime
    private let layout = LayoutEngine(measurer: GeometryMeasurer())
    private let displayList = DisplayList()

    public init(document: Document) {
        runtime = LoomRuntime(document: document, trust: .app)
        layout.fractionalFrames = true
    }

    public func prepare(state: [String: Value], size: CGSize, theme: LoomTheme) {
        prepare(state: state, size: size, theme: theme, fonts: [:])
    }

    public func prepare(state: [String: Value], size: CGSize, theme: LoomTheme, fonts: [String: NSFont]) {
        for (name, value) in state { runtime.set(name, value) }
        _ = runtime.flush()
        layout.layout(runtime.root, in: size)
        displayList.prepare(root: runtime.root, theme: theme, fonts: fonts)
    }

    @discardableResult
    public func draw(in context: CGContext, dirtyRect: CGRect) -> Bool {
        displayList.draw(in: context, dirtyRect: dirtyRect)
    }

    private static func paint(_ element: Element, origin: CGPoint, theme: LoomTheme, fonts: [String: NSFont]) -> [Paint]? {
        let style = element.style
        if style.hidden { return [] }
        guard style.opacity == 1,
              style.rotation == 0, style.rotation3D == .null, style.scaleX == 1, style.scaleY == 1, style.scale == 1,
              style.gradient == .null, style.mask == .null, style.shadow == 0, style.shadowStyle == .null, style.shader == .null else { return nil }
        if element.kind.isTransparent {
            return children(element, origin: origin, theme: theme, fonts: fonts)
        }
        let frame = element.frame.offsetBy(dx: origin.x + style.offsetX, dy: origin.y + style.offsetY)
        if !style.pathData.isEmpty {
            guard element.children.isEmpty, !style.clip else { return nil }
            return vector(frame, style: style, theme: theme)
        }
        if element.kind == .text {
            guard element.children.isEmpty, !style.clip, style.background == nil, style.borderWidth == 0,
                  let name = element.effectiveFont.style, let font = fonts[name],
                  let color = NSColor(cgColor: theme.color(style.foreground, default: "text")) else { return nil }
            let text = NSAttributedString(string: style.text, attributes: [.font: font, .foregroundColor: color])
            return [.text(text, CGRect(origin: frame.origin, size: text.size()))]
        }
        switch element.kind {
        case .rect, .circle, .zstack, .vstack, .hstack, .spacer: break
        default: return nil
        }
        let ellipse = element.kind == .circle
        let shape = Shape(frame, radius: style.cornerRadius, ellipse: ellipse)
        let color = theme.colorOrNil(style.background ?? (element.kind == .rect || ellipse ? style.foreground : nil))
        guard let content = children(element, origin: frame.origin, theme: theme, fonts: fonts) else { return nil }
        var operations: [Paint] = []
        if let color, let resolved = NSColor(cgColor: color) { operations.append(.fill(shape, resolved)) }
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

    private static func children(_ element: Element, origin: CGPoint, theme: LoomTheme, fonts: [String: NSFont]) -> [Paint]? {
        var operations: [Paint] = []
        for child in element.children {
            guard let childPaint = paint(child, origin: origin, theme: theme, fonts: fonts) else { return nil }
            operations.append(contentsOf: childPaint)
        }
        return operations
    }
}
