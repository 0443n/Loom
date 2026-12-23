import AppKit
@_exported import LoomGlassHosting
import LoomCore
import LoomCoreAnimationCA

public protocol LoomNativeControl: LoomControlPlacement, LoomViewProvider {
    func update(_ element: Element, theme: LoomTheme, animated: Bool)
}

public protocol LoomMediaPlaybackControl: LoomNativeControl {
    var onPlaybackEvent: ((Value) -> Void)? { get set }
}

public protocol LoomNativePlaybackControl: LoomNativeControl {
    func setPlayable(_ playable: Bool)
    var playsInBackgroundWindow: Bool { get }
}

public extension LoomNativePlaybackControl {
    var playsInBackgroundWindow: Bool { false }
}

public protocol LoomNativeMotionControl: LoomNativeControl {
    var appearanceSpringPivot: CGPoint? { get }
    func move(to frame: CGRect, curve: LoomCurve?)
}

public extension LoomNativeMotionControl {
    var appearanceSpringPivot: CGPoint? { nil }
}

public protocol LoomNativeSlot: LoomNativeMotionControl {}

public extension LoomNativeSlot {
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        applySlot(element)
    }

    func applySlot(_ element: Element) { LoomSlotSurface.apply(element, to: view) }

    func move(to frame: CGRect, curve: LoomCurve?) {
        guard let curve, curve.duration > 0, let layer = view.layer else {
            view.frame = frame
            return
        }
        LoomCurve.update(layer, properties: [.position, .bounds], curve: curve) { view.frame = frame }
    }
}

public final class LoomViewSlot: LoomNativeSlot, LoomNativeHostProvider {
    public var hitPolicy: LoomNativeHitPolicy = .view
    public var onUpdate: ((Element) -> Void)?
    public let nativeHost: LoomHost
    public let owner: AnyObject?

    public init(_ view: LoomHost, owner: AnyObject? = nil) {
        self.owner = owner
        nativeHost = view
    }

    public func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        applySlot(element)
        onUpdate?(element)
    }
}

public protocol LoomHostFramedControl: LoomNativeControl {
    func slotChanged(_ frame: CGRect)
}

public extension LoomHostFramedControl {
    func slotChanged(_ frame: CGRect) {}
}

public protocol LoomNativeTextInput: LoomNativeControl, LoomResponderProvider {
    var onSubmit: ((String) -> Void)? { get set }
    func shake()
    func shake(silent: Bool)
}

public extension LoomNativeTextInput {
    func shake(silent: Bool) { shake() }
}

public typealias LoomNativeControlFactory = (_ element: Element, _ changed: @escaping (Value) -> Void) -> LoomNativeControl?
public typealias LoomNativeControlMeasure = (_ element: Element, _ maxWidth: CGFloat) -> CGSize?

public struct LoomNativePreview {
    public var frame: CGRect
    public var image: CGImage?

    public init(frame: CGRect, image: CGImage?) {
        self.frame = frame
        self.image = image
    }
}

public typealias LoomNativeControlPreview = (_ element: Element, _ size: CGSize, _ scale: CGFloat) -> LoomNativePreview?

extension LoomView {
    var ownHit: AnyObject { self }
    var isHosted: Bool { superview != nil }

    func routedHit(_ point: CGPoint, standard: () -> LoomHost?) -> LoomHost? {
        let hit = routeHit(at: convert(point, from: superview), overflowing: { overflowingChildHit(point) },
                           native: { resolveNativeHit(standard(), point: point, root: self, rootHit: self) })
        return hit as? LoomHost
    }

    private func overflowingChildHit(_ point: CGPoint) -> LoomHost? {
        guard !childDocuments.isEmpty else { return nil }
        for control in natives.values {
            guard let control = control as? LoomChildDocumentControl, control.drawsOutsideFrame, control.hitPolicy != .none else { continue }
            let child = control.child
            guard let host = child.superview, !child.isHiddenOrHasHiddenAncestor else { continue }
            let inHost = host.convert(point, from: superview)
            guard !child.frame.contains(inHost) else { continue }
            let local = child.convert(inHost, from: host)
            for sub in child.subviews.reversed() where !sub.isHidden {
                if let hit = sub.hitTest(local) { return hit }
            }
            if control.hitPolicy == .view, child.interactiveElement(at: local) != nil { return child }
        }
        return nil
    }

    func resolveNativeHit(_ hit: LoomHost?, point: CGPoint, root: LoomHost, rootHit: LoomHost?) -> LoomHost? {
        guard let hit, hit !== root, !natives.isEmpty else { return hit }
        guard let hit = hit.appKitView, let root = root.appKitView else { return nil }
        let outer = root.superview, clippedAt = root === self && !clipOwners.isEmpty ? convert(point, from: superview) : nil
        return LoomNativeHitWalk(
            root: root, rootHit: rootHit?.appKitView, owner: self,
            parent: { $0.superview },
            children: { $0.subviews },
            passes: { view, isHitItself in
                self.natives.first { $0.value.view === view }.map { self.passesHits($0.key, $0.value.hitPolicy, isHitItself: isHitItself, clippedAt: clippedAt) }
            },
            hit: { $0.hitTest($1.convert(point, from: outer)) },
            raisedHit: { view in
                guard let raised = view as? LoomRaisedView, let owner = raised.owner, !raised.isHidden else { return nil }
                return owner.renderer.raisedHit(raised.convert(point, from: outer), in: raised.content) ? owner : nil
            }
        ).resolve(hit)
    }
}

public enum LoomAssets {
    public static func data(_ name: String) -> Data? { NSDataAsset(name: name)?.data }
}

public struct LoomImage: Hashable {
    private let native: NSImage

    public init(_ image: CGImage) { self.init(image, size: image.systemSize) }
    public init(_ image: CGImage, size: CGSize) { native = NSImage(cgImage: image, size: size) }
    public init(size: CGSize) { native = NSImage(size: size) }

    public init?(data: Data) {
        guard let image = NSImage(data: data) else { return nil }
        native = image
    }

    public init?(named name: String, in bundle: Bundle? = nil) {
        guard let image = bundle.map({ $0.image(forResource: name) }) ?? NSImage(named: name) else { return nil }
        native = image
    }

    @available(macOS 11.0, *)
    public init?(symbol name: String, size: CGFloat, weight: LoomFontWeight) {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight.native)) else { return nil }
        native = image
    }

    public init?(vector: LoomVector, scaling: LoomVectorTable.Scaling = .vector, raster: LoomIconRaster = .shared) {
        guard let image = LoomIconImage.make(vector, scaling: scaling, raster: raster) else { return nil }
        native = image
    }

    public var size: CGSize { native.size }
    public var cgImage: CGImage? { native.cgImage(forProposedRect: nil, context: nil, hints: nil) }
    public func cgImage(scale: CGFloat, size: CGSize? = nil) -> CGImage? {
        var rect = CGRect(origin: .zero, size: size ?? native.size)
        return native.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: AffineTransform(scale: scale)])
    }

    public var identity: AnyObject { native }
    public var pattern: CGColor { NSColor(patternImage: native).cgColor }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.native === rhs.native }
    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(native)) }

    public func precomposed(_ color: CGColor? = nil, flipVertical: Bool = false, flipHorizontal: Bool = false, scale: CGFloat = System.backingScale, zoom: CGFloat = 1) -> CGImage {
        native.precomposed(color, flipVertical: flipVertical, flipHorizontal: flipHorizontal, scale: scale, zoom: zoom)
    }
}

public extension LoomImage {
    struct Weak {
        private weak var native: NSImage?
        public init(_ image: LoomImage) { native = image.native }
        public var image: LoomImage? { native.map { LoomImage($0) } }
    }

    init(_ image: NSImage) { native = image }
    var nsImage: NSImage { native }
}

public final class LoomImageLoad {
    private let display = ImageLayer()
    private var request: LoomImageRequest?
    private var generation = 0
    public var layer: CALayer { display }
    public var didDisplay: ((CGImage) -> Void)? { didSet { noteDisplay() } }
    public var image: CGImage? {
        get { display.contents as! CGImage? }
        set { display.applyLoaded(newValue, animated: false); noteDisplay() }
    }

    public init() {
        display.anchorPoint = .zero
    }

    public var preventsCapture = false {
        didSet {
            guard LoomImageLoadPlan.shouldResetCaptureMask(oldValue: oldValue, newValue: preventsCapture) else { return }
            clear()
            guard preventsCapture, #available(macOS 10.15, *) else { display.mask = nil; return }
            let placeholder = LoomCaptureMask.Placeholder()
            display.mask = placeholder
            LoomCaptureMask.make { [weak display, weak placeholder] mask in
                guard let display, let placeholder, display.mask === placeholder else { return }
                mask.frame = display.bounds
                display.mask = mask
            }
        }
    }

    public func noteDisplay() {
        if let image { didDisplay?(image) }
    }

    public func clear() {
        cancel()
        image = nil
    }

    public func cancel() {
        generation &+= 1
        let previous = request
        request = nil
        previous?.cancel()
    }

    public func load(_ start: (@escaping (CGImage?, Bool) -> Void) -> LoomImageRequest?) {
        let next = generation &+ 1
        cancel()
        guard LoomImageLoadPlan.shouldDeliverLoad(currentGeneration: generation, expectedGeneration: next) else { return }
        let pending = start { [weak self] image, animated in
            guard let self, LoomImageLoadPlan.shouldDeliverLoad(currentGeneration: generation, expectedGeneration: next) else { return }
            display.applyLoaded(image, animated: LoomImageLoadPlan.shouldAnimateLoad(animated: animated, hasExistingContents: display.contents != nil))
            noteDisplay()
        }
        if LoomImageLoadPlan.shouldDeliverLoad(currentGeneration: generation, expectedGeneration: next) { request = pending } else { pending?.cancel() }
    }

    static weak var loading: ImageLayer?
    static var offered: CGImage?

    public static var rasterSpace: CGColorSpace? {
        loading?.rasterSpace
    }

    public static var shownImage: CGImage? {
        guard let layer = loading, layer.offersShown, let contents = layer.contents else { return nil }
        let object = contents as AnyObject
        guard CFGetTypeID(object) == CGImage.typeID else { return nil }
        let image = object as! CGImage
        offered = image
        return image
    }
}

public extension LoomImageOptions {
    func cornerPath(in rect: CGRect) -> CGPath { LoomCornerRadii(self).path(rect) }
}

public protocol LoomInlineMedia: LoomHostedContent {
    func setPlayable(_ playable: Bool)
}

extension LoomCornerRadii {
    init(_ options: LoomImageOptions) {
        self.init()
        topLeading = options.topLeft
        topTrailing = options.topRight
        bottomLeading = options.bottomLeft
        bottomTrailing = options.bottomRight
    }
}
