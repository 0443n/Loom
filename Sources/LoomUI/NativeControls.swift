import AppKit
import LoomCore

public enum LoomNativeHitPolicy {
    case view
    case subviews
    case none
}

public protocol LoomNativeControl: AnyObject {
    var view: NSView { get }
    func update(_ element: Element, theme: LoomTheme, animated: Bool)
    func frame(for rect: CGRect) -> CGRect
    var followsAncestorOpacity: Bool { get }
    var followsAncestorMotion: Bool { get }
    var followsAncestorTransforms: Bool { get }
    var hitPolicy: LoomNativeHitPolicy { get }
    var drawsOutsideFrame: Bool { get }
    var clipsToScrollViewport: Bool { get }
}

public extension LoomNativeControl {
    func frame(for rect: CGRect) -> CGRect { rect }
    var followsAncestorOpacity: Bool { false }
    var followsAncestorMotion: Bool { false }
    var followsAncestorTransforms: Bool { false }
    var hitPolicy: LoomNativeHitPolicy { .view }
    var drawsOutsideFrame: Bool { false }
    var clipsToScrollViewport: Bool { false }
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

private final class LoomSlotMask: CAGradientLayer {}

public extension LoomNativeSlot {
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        applySlot(element)
    }

    func applySlot(_ element: Element) {
        guard let layer = view.layer else { return }
        let style = element.style
        let corners = LoomCornerRadii(style.corners, fallback: style.cornerRadius)
        let radius = corners.map { max($0.topLeading, $0.topTrailing, $0.bottomLeading, $0.bottomTrailing) } ?? style.cornerRadius
        let selected = corners?.maskedCorners ?? LoomCornerRadii.all
        if layer.maskedCorners != selected { layer.maskedCorners = selected }
        if layer.cornerRadius != radius { layer.cornerRadius = radius }
        if layer.masksToBounds != (radius > 0) { layer.masksToBounds = radius > 0 }
        layer.loomContinuousCorners = corners?.continuous ?? false
        guard let content = view.subviews.first?.layer else { return }
        guard case let .record(mask) = style.mask, let stops = mask["verticalFade"]?.asList, stops.count == 2,
              let top = stops[0].asFiniteDouble, let bottom = stops[1].asFiniteDouble else {
            if content.mask is LoomSlotMask { content.mask = nil }
            return
        }
        let start = max(0, min(1, top))
        let end = max(start, min(1, bottom))
        let locations: [NSNumber] = [0, NSNumber(value: Float(start)), NSNumber(value: Float(end)), 1]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let gradient: LoomSlotMask
        if let current = content.mask as? LoomSlotMask {
            gradient = current
        } else {
            gradient = LoomSlotMask()
            let clear = CGColor(gray: 0, alpha: 0)
            let opaque = CGColor(gray: 0, alpha: 1)
            gradient.colors = [clear, opaque, opaque, clear]
            content.mask = gradient
        }
        let frame = CGRect(origin: .zero, size: content.bounds.size)
        if gradient.frame != frame { gradient.frame = frame }
        guard gradient.locations != locations else { return }
        if let duration = mask["duration"]?.asFiniteDouble, duration > 0,
           let from = gradient.presentation()?.locations ?? gradient.locations {
            let curve = LoomCurve(kind: .timing(mask["curve"]?.asString ?? "linear"), duration: duration, delay: 0)
            gradient.add(curve.animation(keyPath: "locations", from: from, to: locations), forKey: "locations")
        }
        gradient.locations = locations
    }

    func move(to frame: CGRect, curve: LoomCurve?) {
        guard let curve, curve.duration > 0, let layer = view.layer else {
            view.frame = frame
            return
        }
        let from = layer.presentation() ?? layer
        let position = from.position
        let bounds = from.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.frame = frame
        CATransaction.commit()
        if position != layer.position {
            layer.add(curve.animation(keyPath: "position", from: NSValue(point: position), to: NSValue(point: layer.position)), forKey: "position")
        }
        if bounds != layer.bounds {
            layer.add(curve.animation(keyPath: "bounds", from: NSValue(rect: bounds), to: NSValue(rect: layer.bounds)), forKey: "bounds")
        }
    }
}

public final class LoomViewSlot: LoomNativeSlot {
    public let view: NSView

    public init(_ view: NSView) {
        self.view = view
    }
}

public protocol LoomHostFramedControl: LoomNativeControl {
    func slotChanged(_ frame: CGRect)
}

public extension LoomHostFramedControl {
    func slotChanged(_ frame: CGRect) {}
}

public protocol LoomNativeTextInput: LoomNativeControl {
    var responder: NSResponder? { get }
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

public struct LoomGlassSpec: Equatable {
    public var radius: CGFloat
    public var tint: CGColor?
    public var tintAlpha: CGFloat
    public var appearance: String?
    public var shadow: Bool
    public var border: Bool
    public var forceBlur: Bool
    public var customTint: Bool

    public init(radius: CGFloat, tint: CGColor? = nil, tintAlpha: CGFloat = 0.3, appearance: String? = nil, shadow: Bool = true, border: Bool = true, forceBlur: Bool = false, customTint: Bool = false) {
        self.radius = radius
        self.tint = tint
        self.tintAlpha = tintAlpha
        self.appearance = appearance
        self.shadow = shadow
        self.border = border
        self.forceBlur = forceBlur
        self.customTint = customTint
    }
}

public struct LoomGlassTransition {
    public var duration: Double
    public var timingFunction: CAMediaTimingFunction
}

public enum LoomHostedGlassLayout {
    case standalone
    case grouped
    case deferred
}

public protocol LoomHostedGlass: AnyObject {
    var view: NSView { get }
    func update(_ spec: LoomGlassSpec, size: CGSize, transition: LoomGlassTransition?)
    func update(_ spec: LoomGlassSpec, size: CGSize, transition: LoomGlassTransition?, layout: LoomHostedGlassLayout)
}

public extension LoomHostedGlass {
    func update(_ spec: LoomGlassSpec, size: CGSize, transition: LoomGlassTransition?, layout: LoomHostedGlassLayout) {
        update(spec, size: size, transition: transition)
    }
}

public typealias LoomGlassFactory = (_ spec: LoomGlassSpec) -> LoomHostedGlass?

public protocol LoomHostedGlassGroup: AnyObject {
    var view: NSView { get }
    func add(_ glass: LoomHostedGlass)
    func remove(_ glass: LoomHostedGlass)
    func setOrder(_ glasses: [LoomHostedGlass]) -> Bool
    func place(_ glass: LoomHostedGlass, frame: CGRect, transition: LoomGlassTransition?) -> [CALayer]
    func press(_ glass: LoomHostedGlass, transform: CATransform3D, spring: LoomSpring?)
    func layout(size: CGSize)
}

public typealias LoomGlassGroupFactory = (_ spacing: CGFloat) -> LoomHostedGlassGroup?
