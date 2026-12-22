import AppKit
import LoomCore

open class LoomHostedArtwork: LoomInlineMedia, LoomHostedLayer {
    public let layer: CALayer
    public let playsMedia: Bool
    public let playbackVisibleAncestorID: String?
    public private(set) weak var host: NSView?
    public private(set) var isPlayable = false
    public private(set) var colorSpace = CGColorSpaceCreateDeviceRGB()

    public init(_ layer: CALayer = SimpleLayer(), playsMedia: Bool = true, visibleAncestor: String? = nil) {
        (self.layer, self.playsMedia, playbackVisibleAncestorID) = (layer, playsMedia, visibleAncestor)
    }

    open func arrange(_ element: Element, size: CGSize, scale: CGFloat, theme: LoomTheme) {}
    open func hostChanged() {}
    open func playbackChanged() {}

    public func update(_ element: Element, size: CGSize, scale: CGFloat, space: CGColorSpace, theme: LoomTheme) {
        colorSpace = space
        arrange(element, size: size, scale: scale, theme: theme)
    }

    public func hosted(in view: NSView?) {
        host = view
        hostChanged()
    }

    public func setPlayable(_ playable: Bool) {
        isPlayable = playable
        playbackChanged()
    }

    public func containsPointer(exposed: Bool = true) -> Bool {
        guard let host, let window = host.window, let root = host.layer, layer.superlayer != nil else { return false }
        let location = window.mouseLocationOutsideOfEventStream, point = host.convert(location, from: nil)
        guard host.visibleRect.contains(point), layer.convert(layer.bounds, to: root).contains(point) else { return false }
        return !exposed || window.contentView?.hitTest(location)?.isDescendant(of: host) == true
    }
}

public extension Element {
    var isMounted: Bool { (renderObject as? CALayer)?.superlayer != nil }
}

open class LoomHostedControl: LoomNativeControl {
    public var view: NSView
    public let followsAncestorOpacity: Bool, followsAncestorMotion: Bool, followsAncestorTransforms: Bool
    private let keepsSize: Bool
    private let apply: ((Element) -> Void)?

    public init(_ view: LoomHost, opacity: Bool = false, motion: Bool = false, transforms: Bool = false, keepsSize: Bool = false, apply: ((Element) -> Void)? = nil) {
        (self.view, followsAncestorOpacity, followsAncestorMotion, followsAncestorTransforms) = (view as! NSView, opacity, motion, transforms)
        (self.keepsSize, self.apply) = (keepsSize, apply)
    }

    open var hitPolicy: LoomNativeHitPolicy { .view }
    open func frame(for rect: CGRect) -> CGRect { keepsSize ? CGRect(origin: rect.origin, size: view.frame.size) : rect }
    open func update(_ element: Element, theme: LoomTheme, animated: Bool) { apply?(element) }
}
