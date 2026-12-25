#if canImport(AppKit) && canImport(CoreText)
import AppKit
import CoreText

struct LetterLineBreaks {
    private enum Kind {
        case letter, digit, separator, closer, opener, quote, apostrophe, hyphen, dash, symbol, surrogate, blank, lineFeed, other

        var isPlain: Bool { self != .surrogate && self != .other }
        var isInWord: Bool { self == .letter || self == .digit }
    }

    private enum Joint { case joined, open, unknown }

    private static let shortest = 128
    private static let hebrew: ClosedRange<UInt16> = 0x5D0...0x5EA

    private let units: String.UTF16View
    private let length: Int
    private var place = 0
    private var index: String.Index

    init?(_ text: NSAttributedString) {
        length = text.length
        guard length >= Self.shortest else { return nil }
        units = text.string.utf16
        index = units.startIndex
        let first = units[index]
        guard first < 0x700 || (0x1E00 ..< 0x2E80).contains(first) || UTF16.isSurrogate(first), Self.wrapsByWords(text) else { return nil }
    }

    private static func wrapsByWords(_ text: NSAttributedString) -> Bool {
        var result = true
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length), options: []) { value, _, stop in
            guard value != nil, (value as? NSParagraphStyle)?.lineBreakMode != .byWordWrapping else { return }
            result = false
            stop.pointee = true
        }
        return result
    }

    func count(at start: Int, width: Double, in typesetter: CTTypesetter) -> Int? {
        guard width > 1, start > 0, start < length else { return nil }
        var letters = self
        guard letters.isProse(at: start) else { return nil }
        let count = CTTypesetterSuggestClusterBreak(typesetter, start, width)
        return count > 0 ? letters.lineEnd(from: start, fitting: start + count).map { $0 - start } : nil
    }

    private mutating func isProse(at start: Int) -> Bool {
        let last = kind(start - 1)
        guard last == .blank || last == .hyphen, kind(before: start - 1).isPlain else { return false }
        let first = kind(start), second = start + 1 < length ? kind(start + 1) : .blank
        switch second {
        case .letter, .digit, .blank, .quote, .apostrophe: return first.isPlain && first != .lineFeed
        default: return false
        }
    }

    private mutating func lineEnd(from start: Int, fitting end: Int) -> Int? {
        var left = kind(end - 1)
        guard left.isPlain else { return nil }
        guard end < length else { return end }
        var right = kind(end)
        if left == .lineFeed { return paragraphEnd(end) }
        if right == .blank { return left == .blank ? nil : blanksEnd(from: end) }
        if end + 1 < length, !kind(end + 1).isPlain { return nil }
        for place in stride(from: end, to: start, by: -1) {
            switch joint(left, right, at: place) {
            case .joined: (left, right) = (kind(before: place - 1), left)
            case .open: return place
            case .unknown: return nil
            }
        }
        return nil
    }

    private mutating func blanksEnd(from start: Int) -> Int? {
        for place in start + 1 ..< length {
            switch kind(place) {
            case .blank: continue
            case .lineFeed: return paragraphEnd(place + 1)
            case .surrogate, .other: return nil
            default: return place
            }
        }
        return length
    }

    private mutating func paragraphEnd(_ end: Int) -> Int? {
        guard end < length else { return end }
        switch kind(end) {
        case .blank, .lineFeed, .other: return nil
        default: return end
        }
    }

    private mutating func joint(_ left: Kind, _ right: Kind, at place: Int) -> Joint {
        switch (left, right) {
        case (.other, _), (_, .other), (.lineFeed, _), (_, .lineFeed), (.surrogate, _): return .unknown
        case (.blank, _): return jointAfterBlanks(right, at: place)
        case (_, .surrogate): return .unknown
        case (_, .separator), (_, .closer), (_, .quote), (_, .apostrophe), (_, .hyphen), (.opener, _), (.quote, _), (.separator, .letter): return .joined
        case (.letter, .letter), (.letter, .digit), (.letter, .opener), (.digit, .letter), (.digit, .digit), (.digit, .opener): return .joined
        case (.apostrophe, .letter): return kind(before: place - 1) == .letter ? .joined : .unknown
        case (.hyphen, .letter): return kind(before: place - 1).isInWord && !Self.hebrew.contains(unit(place - 2)) ? .open : .unknown
        default: return .unknown
        }
    }

    private mutating func jointAfterBlanks(_ right: Kind, at place: Int) -> Joint {
        var first = place - 1
        while first > 0, kind(first - 1) == .blank { first -= 1 }
        switch (first > 0 ? kind(first - 1) : .letter, right) {
        case (.opener, _), (.other, _), (_, .separator), (_, .closer), (_, .apostrophe), (.dash, .dash): return .unknown
        case (.closer, .opener), (.quote, .opener), (.apostrophe, .opener): return .unknown
        default: return .open
        }
    }

    private mutating func kind(before place: Int) -> Kind { place > 0 ? kind(place - 1) : .other }

    private mutating func kind(_ place: Int) -> Kind {
        switch unit(place) {
        case 0x61...0x7A, 0x41...0x5A, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0x24F, 0x386, 0x388...0x481, 0x48A...0x52F, 0x1E00...0x1EFF: return .letter
        case Self.hebrew, 0x620...0x64A, 0x671...0x6D3: return .letter
        case 0x20: return .blank
        case 0x30...0x39: return .digit
        case 0x2C, 0x2E, 0x3A, 0x3B, 0x60C: return .separator
        case 0x21, 0x29, 0x3F, 0x5D, 0x7D, 0xBB, 0x61B, 0x61F, 0x201D: return .closer
        case 0x28, 0x5B, 0x7B, 0xA1, 0xAB, 0xBF, 0x2018, 0x201A, 0x201C, 0x201E: return .opener
        case 0x22, 0x27: return .quote
        case 0x2019: return .apostrophe
        case 0x2D: return .hyphen
        case 0x2013, 0x2014: return .dash
        case 0x0A: return .lineFeed
        case 0x23...0x26, 0x2A, 0x2B, 0x3C...0x3E, 0x40, 0x5C, 0x5E...0x60, 0x7C, 0x7E, 0xA2...0xA9, 0xAE...0xBA, 0xD7, 0xF7: return .symbol
        case 0x2022, 0x2026, 0x20AC, 0x2116, 0x2122: return .symbol
        case 0xD83C...0xD83E: return .surrogate
        case 0xDC00...0xDFFF: return place > 0 && (0xD83C...0xD83E).contains(unit(place - 1)) ? .surrogate : .other
        default: return .other
        }
    }

    private mutating func unit(_ wanted: Int) -> UInt16 {
        index = units.index(index, offsetBy: wanted - place)
        place = wanted
        return units[index]
    }
}
#endif
