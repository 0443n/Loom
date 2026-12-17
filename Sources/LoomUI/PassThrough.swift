import AppKit
import LoomCore

extension LoomView {
    public override func hitTest(_ point: NSPoint) -> NSView? {
        if let hostHitTest { return hostHitTest(point) { defaultHitTest(point) } }
        return defaultHitTest(point)
    }

    private func defaultHitTest(_ point: NSPoint) -> NSView? {
        if let allowsHitTest, !allowsHitTest(convert(point, from: superview)) { return nil }
        if let hitTestRegions {
            guard let superview, !isHidden else { return nil }
            let local = convert(point, from: superview)
            guard hitTestRegions.contains(where: { $0.contains(local) }) else { return unhandledHit(at: point) }
        }
        if let claimsHitBeforeSubviews, !isHiddenOrHasHiddenAncestor {
            let local = convert(point, from: superview)
            if bounds.contains(local), claimsHitBeforeSubviews(local) { return self }
        }
        if passesThroughNonInteractive {
            guard !isHiddenOrHasHiddenAncestor else { return nil }
            let local = convert(point, from: superview)
            return bounds.contains(local) && interactiveElement(at: local) != nil ? self : unhandledHit(at: point)
        }
        let view = super.hitTest(point)
        if passesThroughUnpainted, view === self, !takesClick(at: convert(point, from: superview)) {
            return unhandledHit(at: point)
        }
        return view ?? unhandledHit(at: point)
    }

    private func unhandledHit(at point: CGPoint) -> NSView? {
        guard let claimsUnhandledHit, let superview, !isHiddenOrHasHiddenAncestor else { return nil }
        return claimsUnhandledHit(convert(point, from: superview)) ? self : nil
    }

    public func takesClick(at p: CGPoint) -> Bool {
        if let background = content.backgroundColor, background.alpha > 0 { return true }
        return hit(runtime.root, p, stopsClick) != nil
    }

    private func stopsClick(_ e: Element) -> Bool {
        let s = e.style
        guard s.opacity > 0 else { return false }
        var ancestor: Element? = e
        while let current = ancestor {
            if current.style.hitThrough { return false }
            ancestor = current.parent
        }
        if isInteractive(e) || s.onDrag != nil || s.onPress != nil || s.onScroll != nil || s.onMagnify != nil || s.onRotate != nil || s.onDoubleTap != nil || s.onMenu != nil || s.onDrop != nil || s.onDropHover != nil { return true }
        if e.kind.isScroll || e.kind == .list || e.kind == .hlist { return true }
        if e.kind == .media { return false }
        return Renderer.paintsItself(e)
    }
}
