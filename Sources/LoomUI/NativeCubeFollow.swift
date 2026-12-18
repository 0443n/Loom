import AppKit
import LoomCore

extension LoomView {
    static let cubeFollowKey = "loom.cube"
    static let cubeFadeFollowKey = "loom.cubeFade"
    static let cubeFollowSamples = 30

    static func cubeFace(of e: Element) -> (container: Element, index: Int, state: LoomCubeState)? {
        guard let parent = e.parent, parent.style.cube != .null, let state = LoomCubeState(parent.style.cube),
              let index = parent.children.prefix(2).firstIndex(where: { $0 === e }) else { return nil }
        return (parent, index, state)
    }

    func followCube(_ control: LoomNativeControl, _ e: Element, id: ObjectIdentifier) {
        let view = control.view
        guard let face = LoomView.cubeFace(of: e) else {
            cubeFollowers.remove(id)
            endCubeFollow(view)
            return
        }
        cubeFollowers.insert(id)
        if view.layer == nil { view.wantsLayer = true }
        guard let layer = view.layer else { return }
        let frame = unposedFrameInRoot(face.container)
        let box = face.state.box.map { $0.offsetBy(dx: frame.minX, dy: frame.minY) } ?? frame
        let state = face.state
        let pose = { (progress: CGFloat) in self.nativeLayerTransform(state.transform(face: face.index, at: progress, in: box), view: view, layer: layer) }
        let transform = pose(state.progress)
        let opacity = state.faceOpacity(face.index, at: state.progress)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !CATransform3DEqualToTransform(layer.transform, transform) { layer.transform = transform }
        if layer.opacity != opacity { layer.opacity = opacity }
        CATransaction.commit()
        let settleFrom = (face.container.renderObject as? LoomLayer).flatMap { renderer.cubeSettles[ObjectIdentifier($0)] }
        if let from = settleFrom {
            let samples = LoomView.cubeFollowSamples
            let turn = CAKeyframeAnimation(keyPath: "transform")
            turn.values = (0...samples).map { step in
                NSValue(caTransform3D: pose(from + (state.progress - from) * CGFloat(step) / CGFloat(samples)))
            }
            turn.calculationMode = .linear
            turn.duration = 0.25
            turn.timingFunction = Renderer.cubeSettleCurve
            layer.add(turn, forKey: LoomView.cubeFollowKey)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = state.faceOpacity(face.index, at: from)
            fade.toValue = opacity
            fade.duration = 0.25
            fade.timingFunction = Renderer.cubeFadeCurve
            layer.add(fade, forKey: LoomView.cubeFadeFollowKey)
        } else if !state.settle {
            layer.removeAnimation(forKey: LoomView.cubeFollowKey)
            layer.removeAnimation(forKey: LoomView.cubeFadeFollowKey)
        }
    }

    func endCubeFollow(_ view: NSView) {
        guard let layer = view.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: LoomView.cubeFollowKey)
        layer.removeAnimation(forKey: LoomView.cubeFadeFollowKey)
        layer.transform = CATransform3DIdentity
        layer.opacity = 1
        CATransaction.commit()
    }
}
