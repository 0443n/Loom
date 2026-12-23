import AppKit
import LoomCore

final class LoomWindowActivity {
    static let shared = LoomWindowActivity()

    private let registry = LoomWindowViewRegistry<NSWindow, LoomView>(windowOfView: { $0.window })
    private var observers: [NSObjectProtocol] = []

    func attach(_ view: LoomView, to window: NSWindow) {
        if observers.isEmpty { observe() }
        registry.attach(view, to: window)
    }

    func detach(_ view: LoomView, from window: NSWindow) {
        registry.detach(view, from: window)
    }

    func attachedViewCount(in window: NSWindow) -> Int {
        registry.attachedViewCount(in: window)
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
        return registry.views(of: window)
    }

    private func allViews() -> [LoomView] {
        registry.allViews()
    }
}
