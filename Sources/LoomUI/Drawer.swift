import AppKit
import LoomCore

public enum LoomEasing {
    public static var easeOutCirc: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0, 0.55, 0.45, 1) }
    public static var easeInCirc: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.55, 0, 1, 0.45) }
}

public struct LoomDrawerMotion: Equatable {
    public var duration: TimeInterval
    public var enter: CAMediaTimingFunction
    public var exit: CAMediaTimingFunction
    public var scrimEnter: CAMediaTimingFunction
    public var scrimExit: CAMediaTimingFunction

    public init(duration: TimeInterval, enter: CAMediaTimingFunction, exit: CAMediaTimingFunction, scrimEnter: CAMediaTimingFunction? = nil, scrimExit: CAMediaTimingFunction? = nil) {
        self.duration = max(0, duration)
        self.enter = enter
        self.exit = exit
        self.scrimEnter = scrimEnter ?? enter
        self.scrimExit = scrimExit ?? exit
    }

    public static func named(_ curve: String?, milliseconds: Double? = nil) -> LoomDrawerMotion {
        let duration = (milliseconds ?? 230) / 1000
        switch curve {
        case "easeOutCirc":
            return LoomDrawerMotion(duration: duration, enter: LoomEasing.easeOutCirc, exit: LoomEasing.easeOutCirc, scrimEnter: LoomEasing.easeOutCirc, scrimExit: CAMediaTimingFunction(name: .linear))
        case "desktop":
            return LoomDrawerMotion(duration: duration, enter: CAMediaTimingFunction(controlPoints: 0.16, 0.72, 0.24, 1), exit: CAMediaTimingFunction(controlPoints: 0.4, 0, 0.8, 0.4))
        case "easeInOut":
            return LoomDrawerMotion(duration: duration, enter: CAMediaTimingFunction(name: .easeInEaseOut), exit: CAMediaTimingFunction(name: .easeInEaseOut))
        case "easeOut":
            return LoomDrawerMotion(duration: duration, enter: CAMediaTimingFunction(name: .easeOut), exit: CAMediaTimingFunction(name: .easeOut))
        default:
            return LoomDrawerMotion(duration: duration, enter: CAMediaTimingFunction(name: .easeOut), exit: CAMediaTimingFunction(name: .easeIn))
        }
    }
}

public final class LoomDrawer: NSView {
    public private(set) var content: LoomView
    public let motion: LoomDrawerMotion
    public var maximumPanelWidth: CGFloat = 304 { didSet { needsLayout = true } }
    public var minimumGap: CGFloat = 36 { didSet { needsLayout = true } }
    public var scrimOpacity: CGFloat = 0.32
    public var rightToLeft: Bool = LoomView.interfaceRightToLeft
    public var onDismiss: (() -> Void)?
    public static var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    public private(set) var isClosing = false
    private var keyMonitor: Any?

    public init(content: LoomView, motion: LoomDrawerMotion = .named(nil)) {
        self.content = content
        self.motion = motion
        super.init(frame: .zero)
        wantsLayer = true
        autoresizingMask = [.width, .height]
        addSubview(content)
    }

    public required init?(coder: NSCoder) { nil }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    public var panelWidth: CGFloat { min(maximumPanelWidth, max(0, bounds.width - minimumGap)) }

    public var panelFrame: CGRect {
        CGRect(x: rightToLeft ? bounds.width - panelWidth : 0, y: 0, width: panelWidth, height: bounds.height)
    }

    public override func layout() {
        super.layout()
        if content.frame != panelFrame { content.frame = panelFrame }
    }

    public func present(in parent: NSView) {
        parent.subviews.compactMap { $0 as? LoomDrawer }.filter { $0 !== self }.forEach { $0.removeImmediately() }
        frame = parent.bounds
        parent.addSubview(self)
        content.frame = panelFrame
        content.layoutSubtreeIfNeeded()
        installKeyMonitor()
        animate(entering: true)
    }

    public func replaceContent(_ view: LoomView) {
        guard view !== content else { return }
        let transform = content.layer?.transform
        content.removeFromSuperview()
        content = view
        view.frame = panelFrame
        addSubview(view)
        if let transform { view.layer?.transform = transform }
    }

    public func dismiss() {
        guard !isClosing else { return }
        isClosing = true
        removeKeyMonitor()
        animate(entering: false)
    }

    public func removeImmediately() {
        isClosing = true
        removeKeyMonitor()
        finish()
    }

    public override func mouseDown(with event: NSEvent) {
        if !panelFrame.contains(convert(event.locationInWindow, from: nil)) { dismiss() }
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        isClosing ? nil : super.hitTest(point)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { removeKeyMonitor() }
    }

    func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard !isClosing, let window, event.window === window else { return event }
        if event.keyCode == 53 {
            dismiss()
            return nil
        }
        if event.modifierFlags.contains(.command) { return event }
        return nil
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            self?.handleKeyDown(event) ?? event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func finish() {
        removeFromSuperview()
        let callback = onDismiss
        onDismiss = nil
        callback?()
    }

    static let slideKey = "loom.drawer.slide"
    static let scrimKey = "loom.drawer.scrim"

    private func animate(entering: Bool) {
        let duration = LoomDrawer.reducesMotion() ? 0 : motion.duration
        let slide = entering ? motion.enter : motion.exit
        let scrim = entering ? motion.scrimEnter : motion.scrimExit
        let offset = (rightToLeft ? 1 : -1) * panelWidth
        let closed = NSColor.black.withAlphaComponent(0).cgColor
        let open = NSColor.black.withAlphaComponent(scrimOpacity).cgColor
        content.wantsLayer = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !entering {
            if duration > 0 {
                CATransaction.setCompletionBlock { [weak self] in self?.finish() }
            }
        }
        func change(_ layer: CALayer?, _ keyPath: String, key: String, from: Any, to: Any, timing: CAMediaTimingFunction) {
            guard let layer else { return }
            let start = entering ? from : (layer.presentation()?.value(forKeyPath: keyPath) ?? layer.value(forKeyPath: keyPath) ?? to)
            let end = entering ? to : from
            layer.setValue(end, forKeyPath: keyPath)
            guard duration > 0 else { return }
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = duration
            animation.fromValue = start
            animation.toValue = end
            animation.timingFunction = timing
            layer.add(animation, forKey: key)
        }
        change(content.layer, "transform.translation.x", key: LoomDrawer.slideKey, from: offset, to: CGFloat.zero, timing: slide)
        change(layer, "backgroundColor", key: LoomDrawer.scrimKey, from: closed, to: open, timing: scrim)
        CATransaction.commit()
        if !entering, duration == 0 { finish() }
    }
}
