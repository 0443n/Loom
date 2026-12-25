import Foundation
import LoomCore

extension LoomView {
    var scrollsTitles: ((Element) -> Bool)? {
        renderer.segmentsCount > 0 ? { ($0.renderObject as? SegmentsLayer)?.maximumScrollOffset ?? 0 > 0 } : nil
    }

    func topmostHit(at p: CGPoint, hasGuard: (Element) -> Bool) -> Bool {
        LoomWheelGuard.guards(hit(runtime.root, p, { _ in true })?.0, by: hasGuard)
    }

    func endGlide(of pager: Element) -> CGFloat? {
        guard let s = pager.renderObject as? ScrollLayer else { return nil }
        defer { s.cancelReveal() }
        return s.content.animation(forKey: LoomRevealMotion.key) == nil ? nil : s.content.presentation().map { -$0.position.x }
    }

    func layOutHeldChanges() {
        revealsHeldLayouts = true
        updateNow()
        guard revealsHeldLayouts else { return }
        revealsHeldLayouts = false
        layoutEngine.layout(runtime.root, in: bounds.size)
    }
}
