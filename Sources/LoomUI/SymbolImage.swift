import AppKit
import LoomCore

extension LoomSymbolStyle {
    static func of(_ e: Element, name: String) -> LoomSymbolStyle? {
        style(from: e.style.symbol, isSymbol: ImageLayer.isSymbolName(name))
    }

    static func fallback(_ e: Element, name: String) -> String? {
        fallback(from: e.style.symbol, isSymbol: ImageLayer.isSymbolName(name), available: { isAvailable(name) })
    }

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
        return rasterSize(natural: natural, mode: mode, hasSliceOrNine: false, scale: scale)
    }
}
