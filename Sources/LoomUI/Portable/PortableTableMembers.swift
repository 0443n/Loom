#if LOOM_PORTABLE
import Foundation
import LoomCore

public extension LoomView {
    var isApplyingScroll: Bool { scrolling.isNotifying }
    var scrollAppliedWithinListWindow: Bool { false }
    func isAccessibilityElement() -> Bool { hostAccessibilityIsElement?() ?? !isAccessibilityHidden }
    func mountedMediaDocument(for scroll: Element) -> LoomHostView? {
        let host = scrollContentHost ?? LoomHostView(frame: .zero), place = rect(of: scroll)
        host.isEventLess = true
        host.frame = CGRect(x: place.minX - scroll.scrollOffset.x, y: place.minY - scroll.scrollOffset.y, width: place.width, height: place.height + scroll.maxScrollOffset)
        if host.superview !== self { addSubview(host) }
        scrollContentHost = host
        return host
    }

    func snapshot(id: String) -> LoomPixelImage? { element(id: id).flatMap { surface.picture(of: $0, scale: max(1, window?.backingScaleFactor ?? 1)) } }
    func setPointerCursor(_ name: ((CGPoint) -> String?)?) { surface.pointerCursor = name }
    func isLifted(_ element: Element) -> Bool { surface.isLifted(element) || unprojectedFrame(of: element) != nil }

    func textAction(at point: CGPoint) -> (id: String, payload: Value, frame: CGRect, cursor: String)? {
        surface.textAction(at: point).map { hit in (hit.id, hit.payload, hit.frame, hit.cursor) }
    }
}

extension LoomView {
    func prepareRenderedImage() { updateIfPending() }
    func didAutoscroll(_ element: Element) {}
}
#endif
