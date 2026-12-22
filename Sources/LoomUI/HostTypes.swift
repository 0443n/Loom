import AppKit
@_exported import LoomGeometry
@_exported import protocol LoomCore.LoomFocusTarget
@_exported import protocol LoomCore.LoomHost
@_exported import protocol LoomCore.LoomHostLayer
@_exported import protocol LoomCore.LoomHostWindow

extension NSResponder: LoomFocusTarget {}
extension NSView: LoomHost {
    public var childHosts: [LoomHost] { subviews }
}
extension NSWindow: LoomHostWindow {
    public var focusTarget: LoomFocusTarget? { firstResponder }
}
extension CALayer: LoomHostLayer {}

public extension LoomHost {
    var appKitView: NSView? { self as? NSView }
}

public extension LoomHostLayer {
    var appKitLayer: CALayer? { self as? CALayer }
}

public extension NSWindow {
    @_disfavoredOverload @discardableResult
    func makeFirstResponder(_ target: LoomFocusTarget?) -> Bool { makeFirstResponder(target as? NSResponder) }
}

public extension LoomDrawerMotion {
    func move(_ host: LoomHost, to frame: CGRect) {
        guard duration > 0, let view = host as? NSView else { host.frame = frame; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = enter
            view.animator().frame = frame
        }
    }
}

public extension LoomView {
    func announceLayoutChange(focusingFirst: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard focusingFirst else { return NSAccessibility.post(element: self, notification: .layoutChanged) }
            guard self.window?.isVisible == true, let first = self.accessibilityChildren()?.first else { return }
            NSAccessibility.post(element: self, notification: .layoutChanged, userInfo: [.uiElements: [first]])
        }
    }
}

public extension LoomDocumentModal.Region {
    init(host: LoomHost, rect: CGRect, cornerRadius: CGFloat = 0, onHold: ((Bool) -> Void)? = nil, landing: (() -> LoomHostLayer?)? = nil) {
        self.init(view: host as! NSView, rect: rect, cornerRadius: cornerRadius, onHold: onHold, landingLayer: landing.map { layer in { layer() as? CALayer } })
    }
}

public enum LoomFieldCommand: Equatable {
    case cancel, deleteBackward, submit

    init?(_ selector: Selector) {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)): self = .cancel
        case #selector(NSResponder.deleteBackward(_:)): self = .deleteBackward
        case #selector(NSResponder.insertNewline(_:)): self = .submit
        default: return nil
        }
    }
}

public protocol LoomHostProvider: LoomNativeControl {
    var nativeHost: LoomHost { get }
}

public extension LoomHostProvider {
    var view: NSView { nativeHost as! NSView }
}

public protocol LoomFocusProvider: LoomNativeTextInput {
    var focusTarget: LoomFocusTarget? { get }
}

public extension LoomFocusProvider {
    var responder: NSResponder? { focusTarget as? NSResponder }
}

public protocol LoomLayerProvider: LoomHostedLayer {
    var nativeContent: LoomHostLayer { get }
    func attached(to host: LoomHost?)
}

public extension LoomLayerProvider {
    var layer: CALayer { nativeContent as! CALayer }
    func hosted(in view: NSView?) { attached(to: view) }
    func attached(to host: LoomHost?) {}
}

public extension LoomInlineMedia where Self: LoomLayerProvider {
    func hosted(in view: NSView?) { attached(to: view) }
}
