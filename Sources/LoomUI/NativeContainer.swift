import AppKit
import LoomCore

final class LoomNativeContainerView: NSView {
    let content: NSView
    let takesHits: Bool
    private(set) var mirror = CGPoint(x: 1, y: 1)

    init(_ content: NSView, takesHits: Bool) {
        self.content = content
        self.takesHits = takesHits
        super.init(frame: content.frame)
        wantsLayer = true
        layer?.masksToBounds = true
        content.frame = bounds
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { takesHits ? super.hitTest(point) : nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if content.frame != bounds { content.frame = bounds }
        applyMirror()
    }

    override func updateLayer() {
        super.updateLayer()
        applyMirror()
    }

    func setMirror(_ value: CGPoint) {
        guard value != mirror else { return }
        mirror = value
        applyMirror()
    }

    private func applyMirror() {
        guard let layer else { return }
        let x = bounds.width * (0.5 - layer.anchorPoint.x), y = bounds.height * (0.5 - layer.anchorPoint.y)
        let transform = mirror == CGPoint(x: 1, y: 1) ? CATransform3DIdentity
            : CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), mirror.x, mirror.y, 1), -x, -y, 0)
        guard !CATransform3DEqualToTransform(layer.sublayerTransform, transform) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = transform
        CATransaction.commit()
    }
}

public class LoomNativeContainer: LoomNativeMotionControl {
    public let control: LoomNativeControl
    private let container: LoomNativeContainerView

    public static func wrapping(_ control: LoomNativeControl) -> LoomNativeContainer {
        control is LoomNativePlaybackControl ? LoomNativePlaybackContainer(control) : LoomNativeContainer(control)
    }

    fileprivate init(_ control: LoomNativeControl) {
        self.control = control
        container = LoomNativeContainerView(control.view, takesHits: control.hitPolicy != .none)
    }

    public var view: NSView { container }
    public var hitPolicy: LoomNativeHitPolicy { control.hitPolicy }
    public var followsAncestorOpacity: Bool { control.followsAncestorOpacity }
    public var followsAncestorMotion: Bool { control.followsAncestorMotion }
    public var clipsToScrollViewport: Bool { control.clipsToScrollViewport }
    public func frame(for rect: CGRect) -> CGRect { control.frame(for: rect) }

    public func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        control.update(element, theme: theme, animated: animated)
        let style = element.style
        container.setMirror(CGPoint(x: style.scaleX < 0 ? -1 : 1, y: style.scaleY < 0 ? -1 : 1))
        round(style, animated: animated)
    }

    public func move(to frame: CGRect, curve: LoomCurve?) {
        guard let curve, curve.duration > 0, let layer = container.layer else {
            container.frame = frame
            return
        }
        let shown = layer.presentation() ?? layer
        let inner = control.view.layer.map { ($0, $0.presentation() ?? $0) }
        let position = shown.position, bounds = shown.bounds, mirrored = shown.sublayerTransform
        let content = inner.map { ($0.1.position, $0.1.bounds) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.frame = frame
        CATransaction.commit()
        func add(_ layer: CALayer, _ key: String, _ from: NSValue, _ to: NSValue) {
            if from != to { layer.add(curve.animation(keyPath: key, from: from, to: to), forKey: key) }
        }
        add(layer, "position", NSValue(point: position), NSValue(point: layer.position))
        add(layer, "bounds", NSValue(rect: bounds), NSValue(rect: layer.bounds))
        add(layer, "sublayerTransform", NSValue(caTransform3D: mirrored), NSValue(caTransform3D: layer.sublayerTransform))
        if let layer = inner?.0, let content {
            add(layer, "position", NSValue(point: content.0), NSValue(point: layer.position))
            add(layer, "bounds", NSValue(rect: content.1), NSValue(rect: layer.bounds))
        }
    }

    private func round(_ style: ElementStyle, animated: Bool) {
        guard let layer = container.layer else { return }
        let corners = LoomCornerRadii(style.corners, fallback: style.cornerRadius)
        let radius = corners.map { max($0.topLeading, $0.topTrailing, $0.bottomLeading, $0.bottomTrailing) } ?? style.cornerRadius
        let mask = corners?.maskedCorners ?? LoomCornerRadii.all
        if layer.maskedCorners != mask { layer.maskedCorners = mask }
        layer.loomContinuousCorners = corners?.continuous ?? false
        guard layer.cornerRadius != radius else { return }
        let from = (layer.presentation() ?? layer).cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = radius
        CATransaction.commit()
        guard animated, style.animation > 0 else { return }
        let curve = style.animationCurve ?? LoomCurve(kind: .timing("default"), duration: style.animation, delay: 0)
        layer.add(curve.animation(keyPath: "cornerRadius", from: from, to: radius), forKey: "cornerRadius")
    }
}

final class LoomNativePlaybackContainer: LoomNativeContainer, LoomNativePlaybackControl {
    var playsInBackgroundWindow: Bool { (control as? LoomNativePlaybackControl)?.playsInBackgroundWindow ?? false }
    func setPlayable(_ playable: Bool) { (control as? LoomNativePlaybackControl)?.setPlayable(playable) }
}
