import AppKit

extension LoomView {
    public func mountRenderedLayers(in host: CALayer?) {
        guard let destination = host ?? layer, content.superlayer !== destination else { return }
        cancelPressForReorder()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        destination.addSublayer(content)
        CATransaction.commit()
        renderLayerHost = host
        refreshProjectedTooltips()
    }

    public func refreshProjectedTooltips() {
        if hasTooltips { syncTooltips(includingProjection: true) }
    }

    func projectedPoint(fromView point: CGPoint) -> CGPoint {
        guard renderLayerHost != nil, let layer else { return point }
        return content.convert(point, from: layer)
    }

    func projectedRect(fromView rect: CGRect) -> CGRect {
        guard renderLayerHost != nil, let layer else { return rect }
        return content.convert(rect, from: layer)
    }

    func viewRect(fromProjection rect: CGRect) -> CGRect {
        guard renderLayerHost != nil, let layer else { return rect }
        return layer.convert(rect, from: content)
    }
}
