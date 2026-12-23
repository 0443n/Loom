import LoomCore
import LoomGeometry

final class LoomTextFills {
    static let trackedLimit = LoomTextFillTracker.trackedLimit
    private var tracker: LoomTextFillTracker

    init(onEmptyCanvas: Bool = false) {
        tracker = LoomTextFillTracker(onEmptyCanvas: onEmptyCanvas)
    }

    func roundedRect(_ rect: CGRect, radius: CGFloat, in ctx: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        guard let solid = tracker.takeEmpty(LoomRect(rect)) ? LoomFillGeometry.solidParts(of: rect, radius: radius, under: ctx.ctm) : nil else {
            ctx.addPath(path)
            ctx.fillPath()
            return
        }
        ctx.setBlendMode(.copy)
        ctx.fill(solid)
        ctx.setBlendMode(.normal)
        ctx.addPath(path)
        ctx.addRects(solid)
        ctx.fillPath(using: .evenOdd)
    }

    func note(_ rect: CGRect) {
        tracker.note(LoomRect(rect))
    }
}
