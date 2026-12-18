import AppKit

final class LoomWindowActivity {
    static let shared = LoomWindowActivity()

    private final class ViewBox {
        weak var view: LoomView?
        init(_ view: LoomView) { self.view = view }
    }

    private final class WindowViews {
        weak var window: NSWindow?
        var views: [ObjectIdentifier: ViewBox] = [:]
        init(_ window: NSWindow) { self.window = window }
    }

    private var windows: [ObjectIdentifier: WindowViews] = [:]
    private var observers: [NSObjectProtocol] = []

    func attach(_ view: LoomView, to window: NSWindow) {
        if observers.isEmpty { observe() }
        let key = ObjectIdentifier(window)
        let entry: WindowViews
        if let existing = windows[key], existing.window === window {
            entry = existing
        } else {
            entry = WindowViews(window)
            windows[key] = entry
        }
        entry.views[ObjectIdentifier(view)] = ViewBox(view)
    }

    func detach(_ view: LoomView, from window: NSWindow) {
        let key = ObjectIdentifier(window)
        guard let entry = windows[key], entry.window === window else { return }
        entry.views[ObjectIdentifier(view)] = nil
        if entry.views.isEmpty { windows[key] = nil }
    }

    func attachedViewCount(in window: NSWindow) -> Int {
        guard let entry = windows[ObjectIdentifier(window)], entry.window === window else { return 0 }
        return entry.views.values.filter { $0.view?.window === window }.count
    }

    private func observe() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                self?.views(of: note.object).forEach { $0.windowKeyChanged() }
            })
        }
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                self?.views(of: note.object).forEach { $0.syncWindowMaterials() }
            })
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.allViews().forEach { $0.syncWindowMaterials() }
            })
        }
        observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
            self?.views(of: note.object).forEach { view in
                view.renderer.dustFrozen = view.freezesWindowParticles
                guard LoomView.nativeEmojiPlayback || view.renderer.playsInBackgroundWindow else {
                    view.renderer.updateHostedVisibility()
                    return
                }
                view.refreshInlinePlayback()
            }
        })
    }

    private func views(of object: Any?) -> [LoomView] {
        guard let window = object as? NSWindow else { return [] }
        let key = ObjectIdentifier(window)
        guard let entry = windows[key] else { return [] }
        guard entry.window === window else {
            windows[key] = nil
            return []
        }
        return live(entry, key: key)
    }

    private func allViews() -> [LoomView] {
        var result: [LoomView] = []
        for (key, entry) in windows {
            guard let window = entry.window else {
                windows[key] = nil
                continue
            }
            result.append(contentsOf: live(entry, key: ObjectIdentifier(window)))
        }
        return result
    }

    private func live(_ entry: WindowViews, key: ObjectIdentifier) -> [LoomView] {
        var result: [LoomView] = []
        var dead: [ObjectIdentifier] = []
        for (id, box) in entry.views {
            if let view = box.view, view.window === entry.window {
                result.append(view)
            } else {
                dead.append(id)
            }
        }
        for id in dead { entry.views[id] = nil }
        if entry.views.isEmpty { windows[key] = nil }
        return result
    }
}
