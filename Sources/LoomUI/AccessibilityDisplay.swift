import AppKit
import LoomCore

public enum LoomAccessibilityDisplay {
    public static var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    public static var reduceTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

    static let motionSlot = "env.reduceMotion"
    static let transparencySlot = "env.reduceTransparency"
    private static let runtimes = NSHashTable<LoomRuntime>.weakObjects()
    private static var observer: NSObjectProtocol?

    static func seeded(_ state: [String: Value], for document: Document) -> [String: Value] {
        var state = state
        for (slot, read) in [(motionSlot, reduceMotion), (transparencySlot, reduceTransparency)] where state[slot] == nil && document.slot(named: slot) != nil {
            state[slot] = .bool(read())
        }
        return state
    }

    static func adopt(_ runtime: LoomRuntime) {
        guard runtime.value(of: motionSlot) != nil || runtime.value(of: transparencySlot) != nil else { return }
        runtimes.add(runtime)
        sync(runtime)
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            refresh()
        }
    }

    public static func refresh() {
        for runtime in runtimes.allObjects { sync(runtime) }
    }

    private static func sync(_ runtime: LoomRuntime) {
        for (slot, read) in [(motionSlot, reduceMotion), (transparencySlot, reduceTransparency)] {
            guard let current = runtime.value(of: slot) else { continue }
            let value = Value.bool(read())
            if current != value { runtime.set(slot, value) }
        }
    }
}
