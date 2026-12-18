import AppKit
import LoomCore

extension LoomView {
    public func setPointerRoll(_ roll: Double, reference: String) {
        let driver = renderer.pointerTransforms ?? LoomPointerTransforms(view: self)
        renderer.pointerTransforms = driver
        driver.setRoll(roll, reference: reference)
    }

    public func pointerState(of id: String) -> LoomPointerState? {
        guard let layer = element(id: id)?.renderObject as? LoomLayer else { return nil }
        return renderer.pointerTransforms?.state(of: layer)
    }

    public func observePointer(_ handler: @escaping () -> Void) -> () -> Void {
        let key = nextPointerObserver
        nextPointerObserver += 1
        pointerObservers[key] = handler
        return { [weak self] in
            self?.pointerObservers[key] = nil
        }
    }

    func pointerPosesChanged() {
        for (id, control) in natives where control.followsAncestorTransforms {
            guard let e = renderer.controls[id], e.kind == .media, control.view.superview === self else { continue }
            followAncestorTransforms(control, e)
        }
        for handler in Array(pointerObservers.values) { handler() }
    }

    func ancestorTransform(of e: Element) -> CATransform3D {
        var total = CATransform3DIdentity
        var x: Element? = e
        while let element = x {
            if let layer = element.renderObject as? LoomLayer, !CATransform3DIsIdentity(layer.transform) {
                let frame = unposedFrameInRoot(element)
                let anchor = CGPoint(x: frame.minX + layer.anchorPoint.x * frame.width, y: frame.minY + layer.anchorPoint.y * frame.height)
                let local = CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-anchor.x, -anchor.y, 0), layer.transform), CATransform3DMakeTranslation(anchor.x, anchor.y, 0))
                total = CATransform3DConcat(total, local)
            }
            x = element.parent
        }
        return total
    }

    func followAncestorTransforms(_ control: LoomNativeControl, _ e: Element) {
        let view = control.view
        if view.layer == nil { view.wantsLayer = true }
        guard let layer = view.layer else { return }
        let transform = nativeLayerTransform(ancestorTransform(of: e), view: view, layer: layer)
        guard !CATransform3DEqualToTransform(layer.transform, transform) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = transform
        CATransaction.commit()
    }

    func nativeLayerTransform(_ total: CATransform3D, view: NSView, layer: CALayer) -> CATransform3D {
        let bounds = view.bounds
        let anchorLocal = CGPoint(x: bounds.minX + layer.anchorPoint.x * bounds.width, y: bounds.minY + (view.isFlipped ? layer.anchorPoint.y : 1 - layer.anchorPoint.y) * bounds.height)
        let anchor = view.convert(anchorLocal, to: self)
        var transform = CATransform3DIdentity
        if !CATransform3DIsIdentity(total) {
            transform = CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(anchor.x, anchor.y, 0), total), CATransform3DMakeTranslation(-anchor.x, -anchor.y, 0))
            if !isFlipped {
                let flip = CATransform3DMakeScale(1, -1, 1)
                transform = CATransform3DConcat(CATransform3DConcat(flip, transform), flip)
            }
            transform.m13 = 0
            transform.m23 = 0
            transform.m33 = 1
            transform.m43 = 0
        }
        return transform
    }
}
