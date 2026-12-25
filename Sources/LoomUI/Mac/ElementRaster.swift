import LoomCore
import LoomGeometry

extension LoomView {
    public func renderedImage(of rect: CGRect, scale: CGFloat) -> CGImage? {
        guard let root = layer else { return nil }
        return LoomRaster.image(in: rect, scale: scale, flipped: isFlipped) { root.render(in: $0) }
    }

    func prepareRenderedImage() {}
}
