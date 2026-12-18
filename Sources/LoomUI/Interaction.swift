import AppKit
import LoomCore

public protocol LoomInteractionSnapshotSource: AnyObject {
    var interactionSnapshot: CGImage? { get }
}

public final class LoomInteractionView: NSView {
    weak var host: LoomView?
    let elementId: String
    var capturesSnapshot = true

    init(host: LoomView, elementId: String) {
        self.host = host
        self.elementId = elementId
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var isFlipped: Bool { true }

    public override var isHidden: Bool {
        didSet { if isHidden != oldValue { syncHold() } }
    }

    public override func makeBackingLayer() -> CALayer {
        let layer = LoomInteractionLayer()
        layer.onOpacity = { [weak self] in self?.syncHold() }
        return layer
    }

    fileprivate private(set) var isHeld = false

    private func syncHold() {
        let hold = isHidden || (layer?.opacity ?? 1) == 0
        guard hold != isHeld, let host else { return }
        isHeld = hold
        host.setInteractionHeld(hold, id: elementId)
    }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func accessibilityIsIgnored() -> Bool { true }

    public var elementSnapshot: CGImage? {
        capturesSnapshot ? host?.snapshot(id: elementId) : nil
    }

    public override func copy() -> Any {
        let view = NSView(frame: bounds)
        view.wantsLayer = true
        view.layer?.contents = elementSnapshot
        view.layer?.contentsGravity = .resize
        view.layer?.masksToBounds = true
        if let host = host, let e = host.element(id: elementId), let layer = e.renderObject as? CALayer {
            view.layer?.cornerRadius = layer.cornerRadius
        }
        return view
    }
}

final class LoomInteractionLayer: CALayer {
    var onOpacity: (() -> Void)?

    override var opacity: Float {
        didSet { if opacity != oldValue { onOpacity?() } }
    }
}

public extension LoomView {
    func interactionView(id: String) -> NSView? {
        interactionView(id: id, capturesSnapshot: true)
    }

    func interactionView(id: String, capturesSnapshot: Bool) -> NSView? {
        guard let e = element(id: id) else {
            dropInteractionProxy(id: id)
            return nil
        }
        let frame = rect(of: e)
        guard frame.width > 0, frame.height > 0, frame.intersects(bounds) else {
            dropInteractionProxy(id: id)
            return nil
        }
        let proxy: LoomInteractionView
        if let current = interactionProxies[id] {
            proxy = current
        } else {
            pruneDetachedInteractionProxies()
            proxy = LoomInteractionView(host: self, elementId: id)
            interactionProxies[id] = proxy
        }
        proxy.capturesSnapshot = capturesSnapshot
        if proxy.frame != frame { proxy.frame = frame }
        let cornerRadius = Self.interactionCornerRadius(e, frame: frame)
        if proxy.layer?.cornerRadius != cornerRadius { proxy.layer?.cornerRadius = cornerRadius }
        if proxy.superview !== self { addSubview(proxy, positioned: .below, relativeTo: nil) }
        return proxy
    }

    internal static func interactionCornerRadius(_ e: Element, frame: CGRect) -> CGFloat {
        let layerRadius = (e.renderObject as? CALayer)?.cornerRadius ?? 0
        let declared = e.style.morphRadius
        guard declared != .null else { return layerRadius }
        if case let .double(fixed) = declared { return max(0, min(CGFloat(fixed), min(frame.width, frame.height) / 2)) }
        var radius = layerRadius
        if radius <= 0 { radius = e.style.cornerRadius }
        if radius <= 0, LoomSurfaceValues.field(e.style.backdrop, "material")?.text == "glass" {
            radius = LoomSurfaceValues.number(e.style.backdrop, "radius", "cornerRadius", default: 16)
        }
        return max(0, min(radius, min(frame.width, frame.height) / 2))
    }

    internal func dropInteractionProxy(id: String) {
        guard let proxy = interactionProxies[id], !proxy.isHeld, !interactionHidden.contains(id) else { return }
        proxy.host = nil
        proxy.removeFromSuperview()
        interactionProxies[id] = nil
    }

    internal func pruneDetachedInteractionProxies() {
        guard !interactionProxies.isEmpty else { return }
        var live: Set<String> = []
        func visit(_ e: Element) {
            let id = e.style.id
            if !id.isEmpty, interactionProxies[id] != nil { live.insert(id) }
            for c in e.children where e.hostsChosenAlternative(c) { visit(c) }
        }
        visit(runtime.root)
        for id in Array(interactionProxies.keys) where !live.contains(id) { dropInteractionProxy(id: id) }
    }

    func setInteractionHidden(_ hidden: Bool, id: String) {
        invalidateRenderedText()
        var ids: Set<String> = []
        swap(&ids, &interactionHidden)
        if hidden { ids.insert(id) } else { ids.remove(id) }
        swap(&ids, &interactionHidden)
        if !hidden, let proxy = interactionProxies[id] {
            proxy.host = nil
            proxy.removeFromSuperview()
            interactionProxies[id] = nil
        }
        guard let layer = element(id: id)?.renderObject as? CALayer, layer.isHidden != hidden else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.isHidden = hidden
        CATransaction.commit()
    }

    internal func setInteractionHeld(_ held: Bool, id: String) {
        invalidateRenderedText()
        var ids: Set<String> = []
        swap(&ids, &interactionHidden)
        if held { ids.insert(id) } else { ids.remove(id) }
        swap(&ids, &interactionHidden)
        guard let layer = element(id: id)?.renderObject as? CALayer, layer.isHidden != held else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.isHidden = held
        CATransaction.commit()
    }

    func snapshot(id: String) -> CGImage? {
        guard let e = element(id: id) else { return nil }
        if let source = (e.renderObject as? LoomLayer)?.hosted as? LoomInteractionSnapshotSource {
            return source.interactionSnapshot
        }
        if let layer = e.renderObject as? CALayer, layer.sublayers?.isEmpty ?? true, let contents = layer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
            return (contents as! CGImage)
        }
        let frame = rect(of: e)
        guard frame.width > 0, frame.height > 0, let root = layer else { return nil }
        let scale = window?.backingScaleFactor ?? 2
        let width = Int((frame.width * scale).rounded(.up)), height = Int((frame.height * scale).rounded(.up))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: LoomBitmap.rowBytes(width), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: frame.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        let hiddenLayer = e.renderObject as? CALayer
        let wasHidden = hiddenLayer?.isHidden ?? false
        if wasHidden { hiddenLayer?.isHidden = false }
        root.render(in: ctx)
        if wasHidden { hiddenLayer?.isHidden = true }
        return ctx.makeImage()
    }

    internal func applyInteractionHidden() {
        for id in interactionHidden {
            guard let layer = element(id: id)?.renderObject as? CALayer, !layer.isHidden else { continue }
            layer.isHidden = true
        }
    }
}
