#if LOOM_PORTABLE
import Foundation
import LoomCore
import LoomGeometry

public typealias CGPath = LoomShapePath

public extension LoomShapePath {
    init(roundedRect rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: CGAffineTransform?) {
        let rect = rect.standardized
        let width = max(0, min(cornerWidth, rect.width / 2)), height = max(0, min(cornerHeight, rect.height / 2))
        if width > 0, height > 0 {
            let corner = (width, height)
            self.init(roundedRect: rect, topLeading: corner, topTrailing: corner, bottomTrailing: corner, bottomLeading: corner)
        } else {
            self.init()
            add(rect: rect)
        }
        if let transform { self = mapped { $0.applying(transform) } }
    }

    init(ellipseIn rect: CGRect, transform: CGAffineTransform?) {
        self.init()
        add(ellipseIn: rect.standardized)
        if let transform { self = mapped { $0.applying(transform) } }
    }

    internal mutating func add(rect: CGRect) {
        elements += [.move(rect.origin), .line(CGPoint(x: rect.maxX, y: rect.minY)), .line(CGPoint(x: rect.maxX, y: rect.maxY)), .line(CGPoint(x: rect.minX, y: rect.maxY)), .close]
    }
}

public typealias LoomContextNativeShape = Never
public typealias LoomContextNativeColor = Never

enum LoomContextTextSource {
    case lines(LoomHostTextLayout?, [LoomContextTexts.Picture], CGPoint)
}

extension LoomContextText {
    init(_ lines: LoomHostTextLayout?, pictures: [LoomContextTexts.Picture], at point: CGPoint) {
        self.init(.lines(lines, pictures, point))
    }
}

extension LoomContextColor {
    var color: LoomColor {
        switch self {
        case let .coreGraphics(color): return color
        case let .native(never): switch never {}
        }
    }
}

public struct LoomContextCanvas: LoomPaintCanvas {
    public typealias Shape = LoomContextShape
    public typealias Color = LoomContextColor

    let raster: LoomContextInkRaster

    public func save() { raster.save() }
    public func restore() { raster.restore() }
    public func translate(x: CGFloat, y: CGFloat) { raster.concatenate(LoomTransform(translationX: x, y: y)) }
    public func scale(x: CGFloat, y: CGFloat) { raster.concatenate(LoomTransform(scaleX: x, y: y)) }
    public func concatenate(_ transform: CGAffineTransform) {
        raster.concatenate(LoomTransform(a: transform.a, b: transform.b, c: transform.c, d: transform.d, tx: transform.tx, ty: transform.ty))
    }
    public func clip(to shape: Shape) { raster.clip(to: shape) }
    public func clip(to rect: CGRect, mask: LoomPixelImage) { raster.clip(to: rect, mask: mask) }
    public func setFill(_ color: Color) { raster.state.fill = color.color }
    public func setStroke(_ color: Color) { raster.state.stroke = color.color }
    public func setLine(width: CGFloat) { raster.state.width = width }
    public func setLine(cap: LoomStrokeCap) { raster.state.cap = cap }
    public func setLine(join: LoomStrokeJoin) { raster.state.join = join }
    public func setLine(dash: [CGFloat]) { raster.state.dash = dash }
    public func fill(_ shape: Shape) { raster.fill(shape) }
    public func fill(rect: CGRect) { raster.fill(.rect(rect)) }
    public func stroke(_ shape: Shape, width: CGFloat) { raster.stroke(shape, width: width) }
    public func draw(text: LoomContextText, dirtyRect: CGRect) { raster.draw(text, dirtyRect: dirtyRect) }
    public func draw(ink: LoomContextInk, dirtyRect: CGRect) { raster.draw(ink, dirtyRect: dirtyRect) }
}
#endif
