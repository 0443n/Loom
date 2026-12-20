import AppKit

public struct LoomInterfaceScale: Equatable {
    public let factor: CGFloat
    public let backing: CGFloat
    public var density: CGFloat { backing * factor }
    public var pixel: CGFloat { 1 / density }

    public init(percent: Int, backing: CGFloat, display: CGSize = .zero) {
        let automatic = min(display.width / 1440, display.height / 900)
        let choice = percent == 0 ? ([2, 1.75, 1.5, 1.25, 1.1].first { automatic >= $0 } ?? 1) : CGFloat(percent) / 100
        factor = min(2, max(1, choice))
        self.backing = backing.isFinite && backing > 0 ? backing : 1
    }

    init(factor: CGFloat, density: CGFloat) {
        self.factor = factor
        backing = density / factor
    }

    func stroke(_ width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        if width <= 1 / backing { return pixel }
        return factor == 1 ? width : (width * density).rounded() / density
    }

    func divider(_ frame: CGRect, slot: CGSize, vertical: Bool) -> CGRect {
        var ink = frame
        if vertical {
            if slot.width > 0 && slot.width <= 1 / backing { ink.size.width = pixel }
        } else if slot.height > 0 && slot.height <= 1 / backing {
            ink.size.height = pixel
        }
        return ink
    }

    public func viewport(_ size: CGSize) -> CGSize {
        CGSize(width: size.width / factor, height: size.height / factor)
    }

    public func points(_ length: CGFloat) -> CGFloat {
        (length * density).rounded() / backing
    }

    func minimum(_ size: CGSize, available: CGSize) -> CGSize {
        let width = points(size.width), height = points(size.height)
        return CGSize(width: available.width > 0 ? min(width, available.width) : width,
                      height: available.height > 0 ? min(height, available.height) : height)
    }
}

extension NSWindow {
    var loomRasterScale: CGFloat { LoomWindowScale.shared.metrics(for: self).density }
}

public final class LoomWindowScale: NSObject {
    public static let shared = LoomWindowScale()
    public static let didChange = Notification.Name("LoomWindowScaleDidChange")
    private final class State {
        let documents = NSHashTable<LoomView>.weakObjects()
        var metrics: LoomInterfaceScale
        var minimum: CGSize
        var appliedMinimum: CGSize
        var applying = false
        var viewport: CGSize = .zero

        init(_ window: NSWindow) {
            metrics = LoomInterfaceScale(percent: 100, backing: window.backingScaleFactor)
            minimum = window.minSize
            appliedMinimum = minimum
        }
    }

    private let states = NSMapTable<NSWindow, State>.weakToStrongObjects()
    private var display: ((NSWindow) -> CGRect?)?
    public private(set) var percent = 100

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(activated), name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resized), name: NSWindow.didResizeNotification, object: nil)
        for event in [NSWindow.didChangeScreenNotification, NSWindow.didChangeBackingPropertiesNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: event, object: nil)
        }
    }

    public func install(on window: NSWindow, percent: Int, display: @escaping (NSWindow) -> CGRect?) {
        self.display = display
        self.percent = percent
        register(window)
    }

    public func setPercent(_ value: Int) {
        guard value != percent else { return }
        percent = value
        refresh()
    }

    public func refresh() {
        for window in states.keyEnumerator().allObjects.compactMap({ $0 as? NSWindow }) {
            apply(window, animated: true)
        }
    }

    public func metrics(for window: NSWindow) -> LoomInterfaceScale {
        states.object(forKey: window)?.metrics ?? LoomInterfaceScale(percent: 100, backing: window.backingScaleFactor)
    }

    public func setMinimum(_ size: CGSize, for window: NSWindow) {
        guard let state = states.object(forKey: window) else { window.minSize = size; return }
        state.minimum = size
        state.appliedMinimum = state.metrics.minimum(size, available: display?(window)?.size ?? .zero)
        window.minSize = state.appliedMinimum
    }

    @objc private func activated(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, states.object(forKey: window) == nil, display?(window) != nil else { return }
        register(window)
    }

    @objc private func resized(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let state = states.object(forKey: window),
              !state.applying, state.metrics.factor != 1 else { return }
        resizeContent(window, state: state, from: state.viewport)
    }

    private func resizeContent(_ window: NSWindow, state: State, from old: CGSize) {
        guard let root = window.contentView else { return }
        let size = state.metrics.viewport(root.frame.size)
        state.viewport = size
        if root.bounds.size != size { root.setBoundsSize(size) }
        if root.autoresizesSubviews && old != size {
            root.resizeSubviews(withOldSize: CGSize(width: root.frame.width + old.width - size.width,
                                                    height: root.frame.height + old.height - size.height))
        }
        root.needsLayout = true
    }

    @objc private func screenChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, states.object(forKey: window) != nil else { return }
        apply(window, animated: true)
    }

    private func register(_ window: NSWindow) {
        if states.object(forKey: window) == nil { states.setObject(State(window), forKey: window) }
        apply(window, animated: false)
    }

    func attach(_ view: LoomView, to window: NSWindow) {
        guard display != nil else { return }
        if states.object(forKey: window) == nil {
            guard display?(window) != nil else { return }
            register(window)
        }
        guard let state = states.object(forKey: window) else { return }
        view.scaleController = self
        state.documents.add(view)
        if view.prepareScale(state.metrics), view.committed { view.update(force: true) }
    }

    private func apply(_ window: NSWindow, animated: Bool) {
        guard let state = states.object(forKey: window), !state.applying, let root = window.contentView else { return }
        let available = display?(window) ?? .zero
        let next = LoomInterfaceScale(percent: percent, backing: window.backingScaleFactor, display: available.size)
        let previous = state.metrics
        state.applying = true
        defer { state.applying = false }
        state.metrics = next
        if window.minSize != state.appliedMinimum { state.minimum = window.minSize }
        let minimum = next.minimum(state.minimum, available: available.size)
        if minimum != window.minSize { setMinimum(state.minimum, for: window) }
        guard previous != next else { return }
        let changing = previous.factor != next.factor
        if changing && animated && window.isVisible && !LoomSwitchMotion.reduceMotion {
            let fade = CATransition()
            fade.duration = 0.2
            fade.type = .fade
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            root.layer?.add(fade, forKey: "interfaceScale")
        }
        NotificationCenter.default.post(name: Self.didChange, object: window)
        let documents = state.documents.allObjects.filter { $0.window === window }
        let pending = documents.compactMap { view -> (LoomView, Int)? in
            view.prepareScale(next) ? (view, view.renderPasses) : nil
        }
        if changing {
            let old = root.bounds.size
            if !window.styleMask.contains(.fullScreen), window.frame.width < minimum.width || window.frame.height < minimum.height {
                var frame = window.frame
                frame.size.width = max(frame.width, minimum.width)
                frame.size.height = max(frame.height, minimum.height)
                frame.origin.y = window.frame.maxY - frame.height
                if !available.isEmpty {
                    frame.origin.x = max(available.minX, min(available.maxX - frame.width, frame.minX))
                    frame.origin.y = max(available.minY, min(available.maxY - frame.height, frame.minY))
                }
                let autoresizes = root.autoresizesSubviews
                root.autoresizesSubviews = false
                window.setFrame(frame, display: false)
                root.autoresizesSubviews = autoresizes
            }
            resizeContent(window, state: state, from: old)
            root.layoutSubtreeIfNeeded()
        }
        for (view, passes) in pending where view.window === window {
            if view.committed && passes == view.renderPasses { view.update(force: true) }
            view.notifyThemeListeners()
        }
    }
}
