import LoomGeometry
import QuartzCore

public final class LoomScrollBend {
    public static let depth = LoomScrollBendLayout.depth
    public static let lead = LoomScrollBendLayout.lead
    public static let fade = LoomScrollBendLayout.fade
    private static let strips = LoomScrollBendLayout.stripCount

    public let clip = CALayer()
    public let viewport = CALayer()
    public let edge = CALayer()
    private let edgeMask = CAGradientLayer()
    private var parts: [(strip: CALayer, portal: CALayer)] = []
    private var size = CGSize.zero

    public init?(portal type: CALayer.Type?) {
        guard let type else { return nil }
        clip.masksToBounds = true
        clip.addSublayer(viewport)
        for _ in 0 ..< Self.strips {
            let strip = CALayer()
            strip.anchorPoint = CGPoint(x: 0.5, y: 0)
            strip.masksToBounds = true
            strip.edgeAntialiasingMask = []
            let portal = type.init()
            portal.setValue(viewport, forKey: "sourceLayer")
            portal.setValue(false, forKey: "hidesSourceLayer")
            portal.setValue(false, forKey: "matchesPosition")
            portal.setValue(false, forKey: "matchesTransform")
            strip.addSublayer(portal)
            edge.addSublayer(strip)
            parts.append((strip, portal))
        }
        edgeMask.locations = LoomScrollBendLayout.maskLocations.map { NSNumber(value: $0) }
        edgeMask.colors = LoomScrollBendLayout.maskAlphas.map { CGColor(gray: 0, alpha: $0) }
        edgeMask.startPoint = LoomScrollBendLayout.maskStartPoint
        edgeMask.endPoint = LoomScrollBendLayout.maskEndPoint
        edge.mask = edgeMask
    }

    public func remove() {
        for part in parts { part.portal.setValue(nil, forKey: "sourceLayer") }
        clip.removeFromSuperlayer()
        edge.removeFromSuperlayer()
    }

    public func layout(_ size: CGSize) {
        guard self.size != size else { return }
        self.size = size
        LoomLayerTransaction.begin(animated: false)
        defer { LoomLayerTransaction.commit() }
        let layout = LoomScrollBendLayout(size: size)
        viewport.frame = layout.viewportFrame
        clip.frame = layout.clipFrame
        edge.frame = layout.edgeFrame
        edgeMask.frame = layout.edgeMaskFrame
        for (part, strip) in zip(parts, layout.strips) {
            part.strip.bounds = strip.bounds
            part.strip.position = strip.position
            part.strip.transform = CATransform3D(strip.transform)
            part.portal.frame = strip.portalFrame
        }
    }
}
