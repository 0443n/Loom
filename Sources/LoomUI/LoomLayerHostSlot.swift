import AppKit
import LoomCore

public final class LoomLayerHostSlot: LoomHostedMotionLayer, LoomHostedHitShape {
    public enum Plane {
        case content
        case foreground
        case pointer
    }

    public let plane: Plane
    public let name: String
    public let layer = CALayer()
    public var probe: String?
    public var onChange: (() -> Void)?
    public private(set) var isShown = false
    public private(set) var scale: CGFloat = 0

    public weak var host: LoomLayerHost? {
        didSet {
            guard host !== oldValue else { return }
            if let oldValue { release(oldValue) }
            if plane == .foreground { host?.foregroundSlot = self }
            if plane != .pointer, scale > 0 { host?.scale = scale }
            place()
        }
    }

    public var hostFrame: CGRect? {
        didSet { if hostFrame != oldValue { place() } }
    }

    public init(plane: Plane, name: String) {
        self.plane = plane
        self.name = name
        layer.actions = ["bounds": NSNull(), "position": NSNull(), "sublayers": NSNull()]
    }

    public func update(_ element: Element, size: CGSize, scale: CGFloat, space: CGColorSpace, theme: LoomTheme) {
        guard self.scale != scale else { return }
        self.scale = scale
        if plane != .pointer { host?.scale = scale }
        onChange?()
    }

    public func resize(to size: CGSize, curve: LoomCurve?) {
        LoomCurve.place(layer, in: CGRect(origin: .zero, size: size), curve: nil)
        place()
        onChange?()
    }

    public func setShown(_ shown: Bool) {
        guard isShown != shown else { return }
        isShown = shown
        onChange?()
    }

    public func takesPointer(at point: CGPoint) -> Bool {
        guard let probe, let host, let local = hostPoint(point),
              host.handle(probe, [.string(name), .double(Double(local.x)), .double(Double(local.y))]) else { return false }
        return host.value(of: probe) == .bool(true)
    }

    public func hostPoint(_ point: CGPoint) -> CGPoint? {
        guard let host, host.layer.superlayer != nil, layer.superlayer != nil else { return nil }
        return host.layer.convert(point, from: layer)
    }

    @discardableResult
    public func deliver(_ handler: String, at point: CGPoint, _ arguments: [Value] = []) -> Bool {
        guard let host, let local = hostPoint(point) else { return false }
        let time = NSApp?.currentEvent?.timestamp ?? CACurrentMediaTime()
        return host.handle(handler, [.string(name), .double(Double(local.x)), .double(Double(local.y))] + arguments + [.double(time)])
    }

    func align() {
        guard plane == .foreground, let host, host.foreground.superlayer === layer, host.layer.superlayer != nil else { return }
        let origin = layer.convert(CGPoint.zero, from: host.layer)
        guard host.foreground.position != origin else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.foreground.position = origin
        CATransaction.commit()
    }

    private func place() {
        guard let host else { return }
        switch plane {
        case .content:
            let frame = hostFrame ?? CGRect(origin: .zero, size: layer.bounds.size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if host.layer.superlayer !== layer { layer.addSublayer(host.layer) }
            if host.layer.position != frame.origin { host.layer.position = frame.origin }
            CATransaction.commit()
            host.size = frame.size
            host.foregroundSlot?.align()
        case .foreground:
            if host.foreground.superlayer !== layer { layer.addSublayer(host.foreground) }
            align()
        case .pointer:
            break
        }
    }

    private func release(_ old: LoomLayerHost) {
        switch plane {
        case .content:
            if old.layer.superlayer === layer { old.layer.removeFromSuperlayer() }
        case .foreground:
            if old.foreground.superlayer === layer { old.foreground.removeFromSuperlayer() }
            if old.foregroundSlot === self { old.foregroundSlot = nil }
        case .pointer:
            break
        }
    }
}
