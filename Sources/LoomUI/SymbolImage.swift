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

    static func isAvailable(_ name: String) -> Bool { LoomSymbolAvailability.isAvailable(name) }

    private struct SizeKey: Hashable {
        let name: String
        let size: CGFloat
        let weight: String
    }

    private static let lock = NSLock()
    private static var naturalSizes: [SizeKey: CGSize] = [:]

    static func naturalSize(_ e: Element) -> CGSize? {
        guard #available(macOS 11.0, *), let style = of(e, name: e.style.image), style.size > 0, isAvailable(e.style.image) else { return nil }
        let key = SizeKey(name: e.style.image, size: style.size, weight: style.weight ?? e.effectiveFont.weight ?? "regular")
        lock.lock()
        let known = naturalSizes[key]
        lock.unlock()
        if let known { return known }
        let config = NSImage.SymbolConfiguration(pointSize: key.size, weight: LoomTheme.weight(key.weight).native)
        guard let size = NSImage(systemSymbolName: key.name, accessibilityDescription: nil)?.withSymbolConfiguration(config)?.size, size.width > 0, size.height > 0 else { return nil }
        lock.lock()
        if naturalSizes.count >= 256 { naturalSizes.removeAll() }
        naturalSizes[key] = size
        lock.unlock()
        return size
    }

    static func rasterSize(_ e: Element, mode: String, scale: CGFloat) -> CGSize? {
        guard !mode.isEmpty, LoomImageTransform.nine(mode) == nil, LoomImageTransform.slice(mode) == nil, scale > 0, let natural = naturalSize(e) else { return nil }
        return CGSize(width: ceil(natural.width * scale) / scale, height: ceil(natural.height * scale) / scale)
    }

    static func drawRect(natural: CGSize, in size: CGSize, shrinkOnly: Bool) -> CGRect {
        let fit = min(size.width / max(natural.width, 1), size.height / max(natural.height, 1))
        let f = shrinkOnly ? min(fit, 1) : fit
        let w = natural.width * f, h = natural.height * f
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}
