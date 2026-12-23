import AppKit
@_exported import struct LoomGlassHosting.System
import LoomCore
@_exported import LoomCoreAnimationCA
@_exported import LoomGeometry
@_exported import protocol LoomCore.LoomFocusTarget
@_exported import protocol LoomCore.LoomHost
@_exported import protocol LoomCore.LoomHostLayer
@_exported import protocol LoomCore.LoomHostWindow
@_exported import enum LoomCore.LoomEventKind
@_exported import struct LoomCore.LoomEventPhase
@_exported import protocol LoomCore.LoomInputEvent
@_exported import struct LoomCore.LoomModifierFlags

final class LoomRendererHost {
    weak var view: NSView?
    weak var mediaView: NSView?
}

extension Renderer {
    var hostView: NSView? {
        get { nativeHost.view }
        set { nativeHost.view = newValue }
    }

    var mediaVisibilityView: NSView? {
        get { nativeHost.mediaView }
        set { nativeHost.mediaView = newValue }
    }

    var mediaOwnerView: NSView? { mediaVisibilityView ?? hostView }
}

extension CALayer {
    var isHostFlipped: Bool? { (delegate as? NSView)?.isFlipped }
}

extension LoomFont {
    func width(of text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: self]).width }
}

public extension LoomDrawerMotion {
    func move(_ host: LoomHost, to frame: CGRect) { host.move(to: frame, duration: duration, timing: enter) }
}

public extension LoomView {
    @_spi(LoomTools) static var input: LoomInputHost = LoomAppKitInput()

    static var scrollInverted: () -> Bool = { System.isScrollInverted }
    static var isScrollInverted: Bool { scrollInverted() }

    var pressTapEvent: LoomInputEvent? { LoomOpeningPress.event(for: self) }

    internal static func fieldKeyName(_ selector: Selector, event: LoomInputEvent?) -> String? {
        LoomFieldCommand.keyName(selector) ?? event.flatMap { $0.keyCode == 53 ? "escape" : shortcutKeyName($0) }
    }

    func announceLayoutChange(focusingFirst: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard focusingFirst else { return self.postLayoutChange() }
            guard self.window?.isVisible == true, let first = self.accessibilityChildren()?.first else { return }
            self.postLayoutChange(focusing: first)
        }
    }
}

public extension LoomDocumentModal.Region {
    init(host: LoomHost, rect: CGRect, cornerRadius: CGFloat = 0, onHold: ((Bool) -> Void)? = nil, landing: (() -> LoomHostLayer?)? = nil) {
        self.init(view: host.appKitView!, rect: rect, cornerRadius: cornerRadius, onHold: onHold, landingLayer: landing.map { layer in { layer()?.appKitLayer } })
    }
}

extension LoomNativeControl {
    func removeHostedView() { view.removeFromSuperview() }
}

public protocol LoomHostProvider: LoomNativeControl, LoomNativeHostProvider {}

public protocol LoomFocusProvider: LoomNativeTextInput, LoomFocusTargetProvider {}

public protocol LoomLayerProvider: LoomHostedLayer, LoomNativeContentProvider {}

extension LoomSpinnerBinding {
    public static var presentToast: ((LoomHostWindow, Bool, @escaping () -> Void) -> (() -> Void)?)?
}

extension LoomView {
    func moveActions(for e: Element) -> [NSAccessibilityCustomAction] {
        guard let (group, actions) = reorderActions(for: e) else { return [] }
        return actions.map { action in
            NSAccessibilityCustomAction(name: action.name, handler: { [weak self, weak group] in
                guard let self, let group else { return false }
                return self.accessibilityMove(group, by: action.offset)
            })
        }
    }

    func postReorderLayoutChange() {
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }
}

extension LoomRasterSpace {
    static func of(_ window: LoomHostWindow?) -> CGColorSpace {
        guard let window else { return sRGB }
        return canonical(window.displayColorSpace)
    }
}

extension LoomShaderState {
    var displaySpace: CGColorSpace {
        let w = window
        return w?.colorSpace?.cgColorSpace ?? (w?.screen ?? NSScreen.main)?.colorSpace?.cgColorSpace ?? LoomRasterSpace.sRGB
    }

    var window: NSWindow? {
        var l: CALayer? = owner
        while let x = l {
            if let v = x.delegate as? NSView { return v.window }
            l = x.superlayer
        }
        return nil
    }
}

public extension NSView {
    func _change(pos position: NSPoint, animated: Bool, removeOnCompletion: Bool = true, duration: Double = 0.2, timingFunction: CAMediaTimingFunctionName = CAMediaTimingFunctionName.easeOut, forceAnimateIfHasAnimation: Bool = false, completion: ((Bool) -> Void)? = nil) {
        guard position != frame.origin else {
            completion?(true)
            return
        }
        func animate(_ layer: CALayer) {
            let moving = layer.animation(forKey: "position") != nil
            guard animated || (forceAnimateIfHasAnimation && moving) else {
                layer.removeAnimation(forKey: "position")
                return
            }
            let origin = moving ? layer.presentation()?.frame.origin ?? frame.origin : frame.origin
            layer.animatePosition(from: origin, to: position, duration: duration, timingFunction: timingFunction, removeOnCompletion: removeOnCompletion, completion: completion)
        }
        if self is NSVisualEffectView { layer?.sublayers?.forEach(animate) }
        if let layer { animate(layer) }
        setFrameOrigin(position)
        if !animated || layer == nil { completion?(true) }
    }

    func shake(beep: Bool = true) {
        if let layer {
            let p = layer.position
            layer.shake(0.04, from: CGPoint(x: p.x - 3, y: p.y), to: CGPoint(x: p.x + 3, y: p.y))
        }
        if beep { LoomModalMorph.beep() }
    }

    func _change(size: NSSize, animated: Bool, duration: Double = 0.2, timingFunction: CAMediaTimingFunctionName = .easeOut, completion: ((Bool) -> Void)? = nil) {
        guard size != frame.size else {
            completion?(true)
            return
        }
        if let layer, animated {
            let resizing = layer.animation(forKey: "bounds") != nil || layer.animation(forKey: "bounds.size.height") != nil
            var start = layer.bounds
            if resizing, let presentation = layer.presentation() { start.size = presentation.bounds.size }
            if start.width == size.width {
                layer.removeAnimation(forKey: "bounds")
                layer.animate(from: NSNumber(value: Double(start.height)), to: NSNumber(value: Double(size.height)), keyPath: "bounds.size.height", timingFunction: timingFunction, duration: duration, removeOnCompletion: true, completion: completion)
            } else {
                layer.removeAnimation(forKey: "bounds.size.height")
                layer.animateBounds(from: start, to: CGRect(origin: .zero, size: size), duration: duration, timingFunction: timingFunction, removeOnCompletion: true, completion: completion)
            }
        } else {
            layer?.removeAnimation(forKey: "bounds")
            layer?.removeAnimation(forKey: "bounds.size.height")
        }
        frame.size = size
        if !animated || layer == nil { completion?(true) }
    }

    func _change(opacity to: CGFloat, animated: Bool = true, removeOnCompletion: Bool = true, duration: Double = 0.2, timingFunction: CAMediaTimingFunctionName = CAMediaTimingFunctionName.easeOut, completion: ((Bool) -> Void)? = nil) {
        guard let layer, layer.opacity != Float(to) else {
            completion?(true)
            return
        }
        if animated {
            let start = layer.animation(forKey: "opacity") == nil ? layer.opacity : layer.presentation()?.opacity ?? layer.opacity
            layer.animateAlpha(from: CGFloat(start), to: to, duration: duration, timingFunction: timingFunction, removeOnCompletion: removeOnCompletion, completion: completion)
        } else {
            layer.removeAnimation(forKey: "opacity")
        }
        layer.opacity = Float(to)
        if !animated { completion?(true) }
    }
}

public func performSubviewRemoval(_ view: NSView, animated: Bool, duration: Double = 0.2, timingFunction: CAMediaTimingFunctionName = .easeOut, scale: Bool = false, completed: ((Bool) -> Void)? = nil) {
    if animated {
        let from = view.layer?.presentation()?.opacity ?? view.layer?.opacity ?? 1
        view.layer?.animateAlpha(from: CGFloat(from), to: 0, duration: duration, timingFunction: timingFunction, removeOnCompletion: false, completion: { [weak view] finish in
            completed?(finish)
            view?.removeFromSuperview()
        })
        if scale {
            view.layer?.animateScaleCenter(from: 1, to: 0.01, duration: duration, removeOnCompletion: false, timingFunction: timingFunction)
        }
    } else {
        view.removeFromSuperview()
    }
}

public extension ContainedViewLayoutTransition {
    func updateFrame(view: NSView, frame: CGRect, completion: ((Bool) -> Void)? = nil) {
        guard view.frame != frame else { completion?(true); return }
        guard case let .animated(duration, _) = self else {
            view.frame = frame
            completion?(true)
            return
        }
        if view is NSVisualEffectView {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = duration
                context.timingFunction = timingFunction == .spring
                    ? CAMediaTimingFunction(controlPoints: 0.5, 1.0 + 0.4 / 3.0, 1.0, 1.0)
                    : CAMediaTimingFunction(name: timingFunction)
                context.allowsImplicitAnimation = view is NSVisualEffectView
                view.animator().frame = frame
            }, completionHandler: { completion?(true) })
            return
        }
        let resizing = view.frame.size != frame.size
        view._change(size: frame.size, animated: true, duration: duration, timingFunction: timingFunction, completion: resizing ? completion : nil)
        view._change(pos: frame.origin, animated: true, duration: duration, timingFunction: timingFunction, completion: resizing ? nil : completion)
    }
}

public func floorToScreenPixels(_ value: CGFloat) -> CGFloat {
    floorToScreenPixels(System.backingScale, value)
}

public extension CGSize {
    func multipliedByScreenScale() -> CGSize {
        let scale = System.backingScale
        return CGSize(width: width * scale, height: height * scale)
    }
}

public extension CGPoint {
    var toScreenPixel: CGPoint {
        CGPoint(x: floorToScreenPixels(x), y: floorToScreenPixels(y))
    }
}

public extension CGRect {
    var toScreenPixel: CGRect {
        CGRect(x: floorToScreenPixels(origin.x), y: floorToScreenPixels(origin.y), width: floorToScreenPixels(width), height: floorToScreenPixels(height))
    }
}
