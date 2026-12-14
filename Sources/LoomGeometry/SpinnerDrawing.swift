#if canImport(CoreGraphics)
import CoreGraphics
import Foundation

public enum SpinnerDrawing {
    public static let finCount = 12
    public static let stepInterval: TimeInterval = 0.04
    public static let stoppedAlpha: CGFloat = 0.15

    public static func alpha(at position: Int, phase: Int) -> CGFloat {
        pow(0.85, CGFloat((position + phase) % finCount))
    }

    public static func draw(in context: CGContext, size: CGSize, color: (Int) -> CGColor) {
        let length = min(size.width, size.height)
        context.translateBy(x: size.width / 2, y: size.height / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0.234375 * length))
        path.addLine(to: CGPoint(x: 0, y: 0.421875 * length))
        context.setLineWidth(0.0859375 * length)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for fin in 0..<finCount {
            context.setStrokeColor(color(fin))
            context.addPath(path)
            context.closePath()
            context.strokePath()
            context.rotate(by: 2 * .pi / CGFloat(finCount))
        }
    }
}
#endif
