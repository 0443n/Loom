import AppKit

public struct LoomContextText {
    private enum Storage {
        case point(LoomCoreTextBackend.Label, CGPoint)
        case rect(LoomCoreTextBackend.Label, CGRect)
        case layout(AnyObject, CGPoint)
        case glyphs(NSLayoutManager, NSTextContainer, CGPoint)
    }

    private let storage: Storage
    private var calibrated = false

    public init(_ text: LoomCoreTextBackend.Label, at point: CGPoint) {
        storage = .point(text, point)
    }

    public init(_ text: LoomCoreTextBackend.Label, in rect: CGRect) {
        storage = .rect(text, rect)
    }

    @available(macOS 12, *)
    public init(_ manager: NSTextLayoutManager, at point: CGPoint) {
        storage = .layout(manager, point)
    }

    public init(_ layoutManager: NSLayoutManager, container: NSTextContainer, at point: CGPoint) {
        storage = .glyphs(layoutManager, container, point)
    }

    public func calibrated(_ enabled: Bool = true) -> LoomContextText {
        var copy = self
        copy.calibrated = enabled
        return copy
    }

    func draw(in context: CGContext, dirtyRect: CGRect) {
        guard calibrated else { return drawText(in: context, dirtyRect: dirtyRect) }
        let smooths = hypot(context.ctm.a, context.ctm.b) <= 1
        context.saveGState()
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.setAllowsFontSmoothing(smooths)
        context.setShouldSmoothFonts(smooths)
        drawText(in: context, dirtyRect: dirtyRect)
        context.restoreGState()
    }

    private func drawText(in context: CGContext, dirtyRect: CGRect) {
        switch storage {
        case let .point(text, point):
            text.draw(at: point)
        case let .rect(text, rect):
            text.draw(in: rect)
        case let .layout(storage, origin):
            guard #available(macOS 12, *), let manager = storage as? NSTextLayoutManager else { return }
            context.saveGState()
            context.translateBy(x: origin.x, y: origin.y)
            manager.enumerateTextLayoutFragments(from: nil, options: [.ensuresLayout]) { fragment in
                fragment.draw(at: fragment.layoutFragmentFrame.origin, in: context)
                return true
            }
            context.restoreGState()
        case let .glyphs(manager, container, origin):
            let visible = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
            let glyphs = manager.glyphRange(forBoundingRect: visible, in: container)
            guard glyphs.length > 0 else { return }
            manager.drawBackground(forGlyphRange: glyphs, at: origin)
            manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
        }
    }
}

public indirect enum LoomContextPaint {
    public enum Shape {
        case rect(CGRect)
        case ellipse(CGRect)
        case path(CGPath)
        case bezier(NSBezierPath)

        fileprivate func addClip(in context: CGContext) {
            switch self {
            case let .rect(rect): context.clip(to: rect)
            case let .ellipse(rect):
                context.addEllipse(in: rect)
                context.clip()
            case let .path(path):
                context.addPath(path)
                context.clip()
            case let .bezier(path): path.addClip()
            }
        }

        fileprivate func fill(in context: CGContext) {
            switch self {
            case let .rect(rect): context.fill(rect)
            case let .ellipse(rect): context.fillEllipse(in: rect)
            case let .path(path):
                context.addPath(path)
                context.fillPath()
            case let .bezier(path): path.fill()
            }
        }

        fileprivate func stroke(in context: CGContext, width: CGFloat) {
            switch self {
            case let .rect(rect): context.stroke(rect)
            case let .ellipse(rect): context.strokeEllipse(in: rect)
            case let .path(path):
                context.addPath(path)
                context.strokePath()
            case let .bezier(path):
                path.lineWidth = width
                path.stroke()
            }
        }
    }

    public enum Color {
        case appKit(NSColor)
        case coreGraphics(CGColor)

        fileprivate func setFill(in context: CGContext) {
            switch self {
            case let .appKit(color): color.setFill()
            case let .coreGraphics(color): context.setFillColor(color)
            }
        }

        fileprivate func setStroke(in context: CGContext) {
            switch self {
            case let .appKit(color): color.setStroke()
            case let .coreGraphics(color): context.setStrokeColor(color)
            }
        }
    }

    public struct Line {
        let width: CGFloat
        let cap: CGLineCap?
        let join: CGLineJoin?
        let dash: [CGFloat]?

        public init(width: CGFloat, cap: CGLineCap? = nil, join: CGLineJoin? = nil, dash: [CGFloat]? = nil) {
            self.width = width
            self.cap = cap
            self.join = join
            self.dash = dash
        }
    }

    case group([LoomContextPaint])
    case isolated([LoomContextPaint])
    case culled(CGRect, [LoomContextPaint])
    case clipped(Shape, [LoomContextPaint])
    case transformed(CGAffineTransform, [LoomContextPaint])
    case fill(Shape, Color)
    case stroke(Shape, Color, Line)
    case imageMask(CGImage, CGRect, Color)
    case text(LoomContextText)
    case prepared(LoomContextInk)

    @discardableResult
    public func draw(in context: CGContext, dirtyRect: CGRect) -> Bool {
        LoomContextInk.drawing(in: context, flipped: nil) { replay(in: context, dirtyRect: dirtyRect) }
    }

    @discardableResult
    public func draw(in context: CGContext, dirtyRect: CGRect, flipped: Bool) -> Bool {
        LoomContextInk.drawing(in: context, flipped: flipped) { replay(in: context, dirtyRect: dirtyRect) }
    }

    private func replay(in context: CGContext, dirtyRect: CGRect) {
        switch self {
        case let .group(children):
            Self.draw(children, in: context, dirtyRect: dirtyRect)
        case let .isolated(children):
            context.saveGState()
            Self.draw(children, in: context, dirtyRect: dirtyRect)
            context.restoreGState()
        case let .culled(bounds, children):
            if bounds.intersects(dirtyRect) { Self.draw(children, in: context, dirtyRect: dirtyRect) }
        case let .clipped(shape, children):
            context.saveGState()
            shape.addClip(in: context)
            Self.draw(children, in: context, dirtyRect: dirtyRect)
            context.restoreGState()
        case let .transformed(transform, children):
            context.saveGState()
            context.concatenate(transform)
            Self.draw(children, in: context, dirtyRect: dirtyRect.applying(transform.inverted()))
            context.restoreGState()
        case let .fill(shape, color):
            color.setFill(in: context)
            shape.fill(in: context)
        case let .stroke(shape, color, line):
            color.setStroke(in: context)
            context.setLineWidth(line.width)
            if let cap = line.cap { context.setLineCap(cap) }
            if let join = line.join { context.setLineJoin(join) }
            if let dash = line.dash { context.setLineDash(phase: 0, lengths: dash) }
            shape.stroke(in: context, width: line.width)
        case let .imageMask(image, rect, color):
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            let bounds = CGRect(origin: .zero, size: rect.size)
            context.clip(to: bounds, mask: image)
            color.setFill(in: context)
            context.fill(bounds)
            context.restoreGState()
        case let .text(text):
            text.draw(in: context, dirtyRect: dirtyRect)
        case let .prepared(ink):
            ink.draw(in: context, dirtyRect: dirtyRect)
        }
    }

    private static func draw(_ children: [LoomContextPaint], in context: CGContext, dirtyRect: CGRect) {
        for child in children { child.replay(in: context, dirtyRect: dirtyRect) }
    }
}
