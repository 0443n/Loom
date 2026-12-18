import Foundation
#if canImport(AppKit)
import AppKit
#endif

public enum LoomSymbolAvailability {
    private static let lock = NSLock()
    private static var known: [String: Bool] = [:]

    public static func isAvailable(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count <= 128 else { return false }
        lock.lock()
        let cached = known[name]
        lock.unlock()
        if let cached { return cached }
        var found = false
        #if canImport(AppKit)
        if #available(macOS 11.0, *) { found = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil }
        #endif
        lock.lock()
        if known.count >= 256 { known.removeAll() }
        known[name] = found
        lock.unlock()
        return found
    }
}
