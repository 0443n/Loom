import Foundation

public final class LoomWindowViewRegistry<Window: AnyObject, View: AnyObject> {
    private final class ViewBox {
        weak var view: View?
        init(_ view: View) { self.view = view }
    }

    private final class WindowViews {
        weak var window: Window?
        var views: [ObjectIdentifier: ViewBox] = [:]
        init(_ window: Window) { self.window = window }
    }

    private var windows: [ObjectIdentifier: WindowViews] = [:]
    private let windowOfView: (View) -> Window?

    public init(windowOfView: @escaping (View) -> Window?) {
        self.windowOfView = windowOfView
    }

    public func attach(_ view: View, to window: Window) {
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

    public func detach(_ view: View, from window: Window) {
        let key = ObjectIdentifier(window)
        guard let entry = windows[key], entry.window === window else { return }
        entry.views[ObjectIdentifier(view)] = nil
        if entry.views.isEmpty { windows[key] = nil }
    }

    public func attachedViewCount(in window: Window) -> Int {
        guard let entry = windows[ObjectIdentifier(window)], entry.window === window else { return 0 }
        return entry.views.values.filter {
            guard let view = $0.view else { return false }
            return windowOfView(view) === window
        }.count
    }

    public func views(of window: Window) -> [View] {
        let key = ObjectIdentifier(window)
        guard let entry = windows[key] else { return [] }
        guard entry.window === window else {
            windows[key] = nil
            return []
        }
        return live(entry, key: key)
    }

    public func allViews() -> [View] {
        var result: [View] = []
        for (key, entry) in windows {
            guard let window = entry.window else {
                windows[key] = nil
                continue
            }
            result.append(contentsOf: live(entry, key: ObjectIdentifier(window)))
        }
        return result
    }

    public var trackedWindowCount: Int { windows.count }

    private func live(_ entry: WindowViews, key: ObjectIdentifier) -> [View] {
        var result: [View] = []
        var dead: [ObjectIdentifier] = []
        for (id, box) in entry.views {
            if let view = box.view, windowOfView(view) === entry.window {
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
