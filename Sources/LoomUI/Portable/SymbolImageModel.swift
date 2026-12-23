import Foundation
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

    static func style(from value: Value, isSymbol: Bool) -> LoomSymbolStyle? {
        guard case .record = value, isSymbol else { return nil }
        return LoomSymbolStyle(value)
    }

    static func fallback(from value: Value, isSymbol: Bool, available: () -> Bool) -> String? {
        guard let style = style(from: value, isSymbol: isSymbol), let fallback = style.fallback, !available() else { return nil }
        return fallback
    }

    static func isAvailable(_ name: String) -> Bool { LoomSymbolAvailability.isAvailable(name) }

    static func rasterSize(natural: CGSize, mode: String, hasSliceOrNine: Bool, scale: CGFloat) -> CGSize? {
        guard !mode.isEmpty, !hasSliceOrNine, scale > 0 else { return nil }
        return CGSize(width: ceil(natural.width * scale) / scale, height: ceil(natural.height * scale) / scale)
    }

    static func drawRect(natural: CGSize, in size: CGSize, shrinkOnly: Bool) -> CGRect {
        let fit = min(size.width / max(natural.width, 1), size.height / max(natural.height, 1))
        let f = shrinkOnly ? min(fit, 1) : fit
        let w = natural.width * f, h = natural.height * f
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}
