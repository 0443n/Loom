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
        case clip(Shape, [Paint])

        var bounds: CGRect {
            switch self {
            case let .fill(shape, _), let .clip(shape, _): return shape.bounds
            case let .stroke(bounds, _, _, _): return bounds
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

        func prepare(root: Element, theme: LoomTheme) {
            operations = LoomContextInk.paint(root, origin: .zero, theme: theme)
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
        for (name, value) in state { runtime.set(name, value) }
        _ = runtime.flush()
        layout.layout(runtime.root, in: size)
        displayList.prepare(root: runtime.root, theme: theme)
    }

    @discardableResult
    public func draw(in context: CGContext, dirtyRect: CGRect) -> Bool {
        displayList.draw(in: context, dirtyRect: dirtyRect)
    }

    private static func paint(_ element: Element, origin: CGPoint, theme: LoomTheme) -> [Paint]? {
        let style = element.style
        if style.hidden { return [] }
        guard style.opacity == 1, style.pathData.isEmpty,
              style.rotation == 0, style.rotation3D == .null, style.scaleX == 1, style.scaleY == 1, style.scale == 1,
              style.gradient == .null, style.mask == .null, style.shadow == 0, style.shadowStyle == .null, style.shader == .null else { return nil }
        if element.kind.isTransparent {
            return children(element, origin: origin, theme: theme)
        }
        switch element.kind {
        case .rect, .circle, .zstack, .vstack, .hstack, .spacer: break
        default: return nil
        }
        let frame = element.frame.offsetBy(dx: origin.x + style.offsetX, dy: origin.y + style.offsetY)
        let ellipse = element.kind == .circle
        let shape = Shape(frame, radius: style.cornerRadius, ellipse: ellipse)
        let color = theme.colorOrNil(style.background ?? (element.kind == .rect || ellipse ? style.foreground : nil))
        guard let content = children(element, origin: frame.origin, theme: theme) else { return nil }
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

    private static func children(_ element: Element, origin: CGPoint, theme: LoomTheme) -> [Paint]? {
        var operations: [Paint] = []
        for child in element.children {
            guard let childPaint = paint(child, origin: origin, theme: theme) else { return nil }
            operations.append(contentsOf: childPaint)
        }
        return operations
    }
}
