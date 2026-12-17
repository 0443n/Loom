import AppKit
import LoomCore

struct LoomSymbolStyle: Hashable {
    let size: CGFloat
    let weight: String?
    let fallback: String?

    init?(_ value: Value) {
        guard case let .record(r) = value else { return nil }
        let size = r["size"]?.asDouble ?? 0
        self.size = size.isFinite ? CGFloat(max(0, min(size, 1024))) : 0
        weight = r["weight"]?.asString.flatMap { $0.isEmpty ? nil : $0 }
        fallback = r["fallback"]?.asString.flatMap { $0.isEmpty ? nil : $0 }
    }

    static func of(_ e: Element, name: String) -> LoomSymbolStyle? {
        guard case .record = e.style.symbol, ImageLayer.isSymbolName(name) else { return nil }
        return LoomSymbolStyle(e.style.symbol)
    }

    static func fallback(_ e: Element, name: String) -> String? {
        guard let style = of(e, name: name), let fallback = style.fallback, !isAvailable(name) else { return nil }
        return fallback
    }

    private static let lock = NSLock()
    private static var availability: [String: Bool] = [:]

    static func isAvailable(_ name: String) -> Bool {
        lock.lock()
        let known = availability[name]
        lock.unlock()
        if let known { return known }
        var found = false
        if #available(macOS 11.0, *) { found = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil }
        lock.lock()
        if availability.count >= 256 { availability.removeAll() }
        availability[name] = found
        lock.unlock()
        return found
    }

    static func drawRect(natural: CGSize, in size: CGSize, shrinkOnly: Bool) -> CGRect {
        let fit = min(size.width / max(natural.width, 1), size.height / max(natural.height, 1))
        let f = shrinkOnly ? min(fit, 1) : fit
        let w = natural.width * f, h = natural.height * f
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}
