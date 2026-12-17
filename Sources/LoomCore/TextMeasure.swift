import Foundation
#if canImport(AppKit)
import AppKit
import CoreText

public enum LoomTextMeasure {
    public struct FontKey: Hashable {
        public var size: CGFloat
        public var weight: String
        public var design: String
        public var monospaced: Bool
        public var digits: Bool
        public var features: String = ""
    }

    struct MeasureKey: Hashable {
        let text: String
        let font: FontKey
        let width: CGFloat
        let lineLimit: Int
    }

    public struct Shaped {
        public let lines: [CTLine]
        public let width: CGFloat
        public let lineHeight: CGFloat
        public let spacing: CGFloat
        public let font: NSFont

        public var height: CGFloat { CGFloat(lines.count) * (lineHeight + spacing) }
    }

    static let lock = NSLock()
    static var fonts: [FontKey: NSFont] = [:]
    static var sizes: [MeasureKey: [Double]] = [:]
    static let cacheLimit = 512

    public static func fontKey(_ value: Value) -> FontKey {
        var key = FontKey(size: 13, weight: "regular", design: "", monospaced: false, digits: false)
        switch value {
        case let .record(r):
            if let size = r["size"]?.asDouble, size.isFinite { key.size = CGFloat(max(1, min(200, size))) }
            if let weight = r["weight"]?.asString { key.weight = weight }
            if let design = r["design"]?.asString, design != "default" { key.design = design }
            key.monospaced = r["monospaced"]?.isTruthy ?? false
            key.digits = r["digits"]?.isTruthy ?? false
            if case let .list(tags)? = r["features"] {
                key.features = tags.compactMap { $0.asString }.filter { tag in tag.utf8.count == 4 && tag.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 | 0x20 >= 97 && $0 | 0x20 <= 122) } }.joined(separator: ",")
            }
        default:
            if let size = value.asDouble, size.isFinite { key.size = CGFloat(max(1, min(200, size))) }
        }
        return key
    }

    public static func font(_ value: Value) -> NSFont { font(fontKey(value)) }

    public static func font(_ key: FontKey) -> NSFont {
        lock.lock()
        let known = fonts[key]
        lock.unlock()
        if let known { return known }
        let weight = fontWeight(key.weight)
        var made: NSFont
        if key.digits {
            made = NSFont.monospacedDigitSystemFont(ofSize: key.size, weight: weight)
        } else if key.monospaced {
            if #available(macOS 10.15, *) { made = NSFont.monospacedSystemFont(ofSize: key.size, weight: weight) } else { made = NSFont.monospacedDigitSystemFont(ofSize: key.size, weight: weight) }
        } else {
            made = NSFont.systemFont(ofSize: key.size, weight: weight)
        }
        if !key.design.isEmpty, #available(macOS 10.15, *) {
            let system: NSFontDescriptor.SystemDesign
            switch key.design {
            case "rounded": system = .rounded
            case "serif": system = .serif
            default: system = .monospaced
            }
            if let descriptor = made.fontDescriptor.withDesign(system), let designed = NSFont(descriptor: descriptor, size: key.size) { made = designed }
        }
        if !key.features.isEmpty {
            let settings: [[NSFontDescriptor.FeatureKey: Any]] = key.features.split(separator: ",").map {
                [NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureTag as String): String($0), NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureValue as String): 1]
            }
            made = NSFont(descriptor: made.fontDescriptor.addingAttributes([.featureSettings: settings]), size: key.size) ?? made
        }
        lock.lock()
        if fonts.count > 64 { fonts.removeAll() }
        fonts[key] = made
        lock.unlock()
        return made
    }

    public static func fontWeight(_ name: String) -> NSFont.Weight {
        switch name {
        case "ultraLight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return .regular
        }
    }

    public static func width(_ value: Value?) -> CGFloat {
        guard let w = value?.asDouble, w.isFinite, w > 0 else { return .greatestFiniteMagnitude }
        return CGFloat(w)
    }

    public static func lineLimit(_ value: Value?) -> Int? {
        guard let n = value?.asInt, n > 0 else { return nil }
        return n
    }

    static func lineWidth(_ line: CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
    }

    public static func shape(_ text: String, font: NSFont, maxWidth: CGFloat, lineLimit: Int?) -> Shaped? {
        guard !text.isEmpty, maxWidth.isFinite, maxWidth > 0 else { return nil }
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let lineHeight = floor(CTFontGetAscent(font) + CTFontGetDescent(font))
        let spacing = floor(lineHeight * 0.12)
        let string = text as NSString
        let length = attributed.length
        var lines: [CTLine] = []
        var width: CGFloat = 0
        var index = 0
        while index < length {
            let line: CTLine
            if lines.count + 1 == lineLimit {
                let original = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: length - index), 0)
                if lineWidth(original) >= maxWidth {
                    let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font]))
                    line = CTLineCreateTruncatedLine(original, Double(maxWidth), .end, token) ?? token
                } else {
                    line = original
                }
                index = length
            } else {
                let suggested = CTTypesetterSuggestLineBreak(typesetter, index, Double(maxWidth))
                let count = suggested > 0 ? suggested : string.rangeOfComposedCharacterSequence(at: index).length
                line = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: count), 100)
                index += count
            }
            width = max(width, ceil(lineWidth(line)))
            lines.append(line)
        }
        return Shaped(lines: lines, width: width, lineHeight: lineHeight, spacing: spacing, font: font)
    }

    public static func measure(_ text: String, font: Value, maxWidth: Value?, lineLimit: Value?) -> [Double] {
        let key = MeasureKey(text: text, font: fontKey(font), width: width(maxWidth), lineLimit: self.lineLimit(lineLimit) ?? 0)
        lock.lock()
        let cached = sizes[key]
        lock.unlock()
        if let cached { return cached }
        let result: [Double]
        if let shaped = shape(text, font: self.font(key.font), maxWidth: key.width, lineLimit: key.lineLimit == 0 ? nil : key.lineLimit) {
            result = [Double(shaped.width), Double(shaped.height), Double(shaped.lines.count)]
        } else {
            result = [0, 0, 0]
        }
        lock.lock()
        if sizes.count >= cacheLimit { sizes.removeAll(keepingCapacity: true) }
        sizes[key] = result
        lock.unlock()
        return result
    }

    static func value(_ size: [Double]) -> Value {
        .list([.double(size[0]), .double(size[1]), .int(Int(size[2]))])
    }
}
#endif
