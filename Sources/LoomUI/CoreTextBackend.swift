import AppKit
import CoreText
import LoomCore

extension LoomTheme: LoomTextPalette {}

public final class LoomCoreTextLayout: LoomTextLayout {
    public let host: LoomHostTextLayout
    public let lineGeometry: [LoomTextLine]
    public let truncated: Bool

    public let selectionText: NSAttributedString?

    init(host: LoomHostTextLayout, truncated: Bool, selectionText: NSAttributedString?) {
        self.selectionText = selectionText
        self.host = host
        self.truncated = truncated
        lineGeometry = zip(host.lines, host.origins).map { line, origin in
            let range = CTLineGetStringRange(line)
            return LoomTextLine(range: NSRange(location: range.location, length: range.length), origin: origin,
                                width: TextSystem.attributedLineWidth(line),
                                rightToLeft: TextSystem.attributedLineContainsRightToLeftRuns(line), glyphCount: CTLineGetGlyphCount(line))
        }
    }

    public var size: CGSize { host.size }
    public var lineHeight: CGFloat { host.lineHeight }

    private func lineIndex(atY y: CGFloat) -> Int? {
        guard !lineGeometry.isEmpty else { return nil }
        for index in 0 ..< lineGeometry.count - 1 where y < (lineGeometry[index].origin.y + lineGeometry[index + 1].origin.y) / 2 {
            return index
        }
        return lineGeometry.count - 1
    }

    public func characterIndex(at point: CGPoint) -> Int? {
        guard let index = lineIndex(atY: point.y) else { return nil }
        let origin = lineGeometry[index].origin
        let found = CTLineGetStringIndexForPosition(host.lines[index], CGPoint(x: point.x - origin.x, y: 0))
        return found == kCFNotFound ? nil : found
    }

    public func offset(ofCharacter index: Int) -> CGPoint? {
        guard index >= 0, index <= host.string.length else { return nil }
        let inside = lineGeometry.firstIndex { NSLocationInRange(index, $0.range) }
        guard let line = inside ?? lineGeometry.lastIndex(where: { NSMaxRange($0.range) == index }) else { return nil }
        let origin = lineGeometry[line].origin
        return CGPoint(x: origin.x + CTLineGetOffsetForStringIndex(host.lines[line], index, nil), y: origin.y)
    }

    public func draw(in context: CGContext, at origin: CGPoint) {
        for (line, lineOrigin) in zip(host.lines, host.origins) {
            context.textPosition = CGPoint(x: origin.x + lineOrigin.x, y: origin.y + lineOrigin.y)
            CTLineDraw(line, context)
        }
    }
}

public final class LoomCoreTextBackend: LoomTextBackend {
    public static let shared = LoomCoreTextBackend()

    struct Shaped {
        let lines: [CTLine]
        let origins: [CGPoint]
        let size: CGSize
        let lineHeight: CGFloat
        let truncated: Bool
    }

    public struct NativeFaces: Hashable {
        public let bold: NSFont
        public let italic: NSFont
        public let boldItalic: NSFont
        public let mono: NSFont
        public let inks: [String: NSColor]
        public let named: [String: NSFont]

        public init(bold: NSFont, italic: NSFont, boldItalic: NSFont, mono: NSFont, inks: [String: NSColor] = [:], named: [String: NSFont] = [:]) {
            self.bold = bold
            self.italic = italic
            self.boldItalic = boldItalic
            self.mono = mono
            self.inks = inks
            self.named = named
        }

        func ink(_ color: ColorRef?) -> NSColor? {
            guard case let .token(name)? = color else { return nil }
            return inks[name]
        }

        func face(for run: LoomRun) -> NSFont? {
            if let name = run.fontName, let face = named[name] { return face }
            if run.mono || run.code { return mono }
            if run.weight != nil { return run.italic ? boldItalic : bold }
            return run.italic ? italic : nil
        }
    }

    private struct LayoutKey: Hashable {
        let request: LoomTextRequest
        let nativeFont: NSFont?
        let nativeInk: NSColor?
        let nativeFaces: NativeFaces?
        let palette: Int
        let fonts: Int

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.palette == rhs.palette && lhs.fonts == rhs.fonts && lhs.nativeFont == rhs.nativeFont && lhs.nativeInk == rhs.nativeInk && lhs.nativeFaces == rhs.nativeFaces &&
                lhs.request == rhs.request && (lhs.request.text === rhs.request.text || lhs.request.text.string.utf8.elementsEqual(rhs.request.text.string.utf8))
        }
    }

    private struct WidthKey: Hashable {
        let text: String
        let font: FontSpec
        let trailingWhitespace: Bool
        let palette: Int
        let fonts: Int
    }

    private let lock = NSLock()
    private var layouts: [LayoutKey: LoomCoreTextLayout] = [:]
    private var previousLayouts: [LayoutKey: LoomCoreTextLayout] = [:]
    private var layoutCost = 0
    private var widths: [WidthKey: CGFloat] = [:]
    private var previousWidths: [WidthKey: CGFloat] = [:]
    private let layoutLimit: Int
    private let costLimit: Int
    private let widthLimit: Int
    private var shapes = 0

    public var shapedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return shapes
    }

    public init(layoutLimit: Int = 1024, costLimit: Int = 4 * 1024 * 1024, widthLimit: Int = 2048) {
        self.layoutLimit = layoutLimit
        self.costLimit = costLimit
        self.widthLimit = widthLimit
    }

    public var cachedLayouts: Int {
        lock.lock()
        defer { lock.unlock() }
        return layouts.count + previousLayouts.count
    }

    public func removeAll() {
        lock.lock()
        layouts.removeAll()
        previousLayouts.removeAll()
        widths.removeAll()
        previousWidths.removeAll()
        layoutCost = 0
        lock.unlock()
    }

    public func layout(_ request: LoomTextRequest, palette: LoomTextPalette) -> LoomTextLayout? {
        coreLayout(request, theme: palette as? LoomTheme ?? .light)
    }

    public func lineHeight(_ font: FontSpec, palette: LoomTextPalette) -> CGFloat {
        let resolved = LoomTextMetrics.font(font, theme: palette as? LoomTheme)
        return floor(CTFontGetAscent(resolved) + CTFontGetDescent(resolved))
    }

    public func width(_ text: String, font: FontSpec, trailingWhitespace: Bool, palette: LoomTextPalette) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let key = WidthKey(text: text, font: font, trailingWhitespace: trailingWhitespace, palette: palette.identity, fonts: LoomTextMetrics.fontsRevision)
        lock.lock()
        if let cached = widths[key] ?? previousWidths[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let line = Self.line(text, font: LoomTextMetrics.font(font, theme: palette as? LoomTheme))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let result = CGFloat(trailingWhitespace ? width : width - CTLineGetTrailingWhitespaceWidth(line))
        lock.lock()
        guard widthLimit > 0, text.utf8.count <= 4096 else {
            lock.unlock()
            return result
        }
        if widths.count >= widthLimit {
            previousWidths = widths
            widths.removeAll(keepingCapacity: true)
        }
        widths[key] = result
        lock.unlock()
        return result
    }

    public func coreLayout(_ request: LoomTextRequest, theme: LoomTheme, nativeFont: NSFont? = nil, nativeInk: NSColor? = nil,
                           nativeFaces: NativeFaces? = nil) -> LoomCoreTextLayout? {
        guard !request.text.string.isEmpty, request.maxWidth.isFinite, request.maxWidth > 0 else { return nil }
        let key = LayoutKey(request: request, nativeFont: nativeFont, nativeInk: nativeInk, nativeFaces: nativeFaces, palette: theme.identity, fonts: LoomTextMetrics.fontsRevision)
        lock.lock()
        if let cached = layouts[key] {
            lock.unlock()
            return cached
        }
        if let previous = previousLayouts.removeValue(forKey: key) {
            store(previous, for: key)
            lock.unlock()
            return previous
        }
        lock.unlock()
        guard let made = make(key, theme: theme) else { return nil }
        lock.lock()
        shapes += 1
        if let cached = layouts[key] ?? previousLayouts[key] {
            lock.unlock()
            return cached
        }
        store(made, for: key)
        lock.unlock()
        return made
    }

    private func store(_ layout: LoomCoreTextLayout, for key: LayoutKey) {
        let cost = layout.host.estimatedCost + (layout.selectionText?.length ?? 0) * 2 + layout.lineGeometry.count * MemoryLayout<LoomTextLine>.stride
        guard layoutLimit > 0, cost <= costLimit else { return }
        if layouts.count >= layoutLimit || layoutCost > costLimit - cost {
            previousLayouts = layouts
            layouts.removeAll(keepingCapacity: true)
            layoutCost = 0
        }
        layouts[key] = layout
        layoutCost += cost
    }

    private func make(_ key: LayoutKey, theme: LoomTheme) -> LoomCoreTextLayout? {
        let request = key.request
        guard let attributed = LoomSpanShaper.attributed(request.text.rich, font: request.font, color: request.color, theme: theme, resolvesInk: true,
                                                       nativeFont: key.nativeFont, nativeInk: key.nativeInk, nativeFaces: key.nativeFaces),
              let shaped = Self.shape(attributed.text, maxWidth: request.maxWidth, alignment: request.alignment,
                                      lineLimit: request.lineLimit == 0 ? nil : request.lineLimit,
                                      truncation: Self.truncation(request.truncation), mode: request.lineMode, alignsToSystemBaseline: request.alignsToSystemBaseline,
                                      wrapsBeforeTruncating: request.wrapsBeforeTruncating) else { return nil }
        let length = attributed.text.length
        let placed = attributed.emojis.filter { $0.range.location >= 0 && $0.range.length > 0 && NSMaxRange($0.range) <= length }
        let rects = placed.isEmpty ? [] : TextBox.embeddedRects(placed.map(\.range), lines: shaped.lines, origins: shaped.origins)
        let emojis = zip(placed, rects).compactMap { emoji, rect in rect.map { (range: emoji.range, id: emoji.id, rect: $0) } }
        guard var host = LoomHostTextLayout(lines: shaped.lines, origins: shaped.origins, size: shaped.size, lineHeight: shaped.lineHeight,
                                            string: attributed.text, paletteIdentity: theme.identity, supported: true,
                                            emojis: emojis, trusted: true) else { return nil }
        if !attributed.links.isEmpty { host = host.withLinks(attributed.links, paletteIdentity: theme.identity) }
        return LoomCoreTextLayout(host: host, truncated: shaped.truncated,
                                  selectionText: key.nativeFont == nil ? nil : attributed.text.copy() as? NSAttributedString)
    }

    static func truncation(_ truncation: LoomTextTruncation) -> CTLineTruncationType {
        switch truncation {
        case .end: return .end
        case .middle: return .middle
        case .start: return .start
        }
    }

    static func shape(_ text: NSAttributedString, maxWidth: CGFloat, alignment: LoomTextAlignment, lineLimit: Int?, truncation: CTLineTruncationType, mode: LoomTextLineMode = .standard,
                      alignsToSystemBaseline: Bool = true, wrapsBeforeTruncating: Bool = false) -> Shaped? {
        guard text.length > 0, maxWidth.isFinite, maxWidth > 0,
              let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { return nil }

        if mode == .textView {
            var options = TextSystem.AttributedParagraphOptions()
            options.rules = .textView
            options.lineLimit = lineLimit
            options.truncation = truncation
            options.penFlush = alignment == .center ? 0.5 : alignment == .trailing ? 1 : 0
            let paragraph = TextSystem.AttributedParagraph(text).shape(width: maxWidth, options: options)
            guard !paragraph.lines.isEmpty else { return nil }
            return Shaped(lines: paragraph.lines.map(\.line), origins: paragraph.glyphOrigins(), size: paragraph.size,
                          lineHeight: paragraph.lineHeight, truncated: paragraph.truncated)
        }
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        let lineHeight = floor(CTFontGetAscent(font) + CTFontGetDescent(font))
        let spacing = floor(lineHeight * 0.12)
        let lift = mode != .compact && alignsToSystemBaseline ? LoomTextBaseline.lift(font, lineHeight: lineHeight, spacing: spacing) : 0
        var lines: [CTLine] = []
        var truncated = false
        var width: CGFloat = 0
        let string = text.string as NSString
        var index = 0
        while index < text.length {
            let line: CTLine
            if mode == .singleLine {
                let original = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: 0, length: text.length), 0)
                truncated = TextSystem.attributedLineWidth(original) > maxWidth
                if truncated {
                    let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: text.attributes(at: 0, effectiveRange: nil)))
                    line = CTLineCreateTruncatedLine(original, Double(maxWidth), truncation, token) ?? token
                } else {
                    line = original
                }
                index = text.length
            } else if mode == .compact {
                let count = CTTypesetterSuggestLineBreak(typesetter, index, Double(maxWidth))
                guard count > 0 else { break }
                if lines.count + 1 == lineLimit, index + count < text.length {
                    let rest = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: text.length - index), 100)
                    let attributes = text.attributes(at: index + count - 1, effectiveRange: nil)
                    let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
                    guard var fitted = CTLineCreateTruncatedLine(rest, Double(maxWidth), truncation, token) else { return nil }
                    var limit = maxWidth
                    for _ in 0 ..< 4 {
                        let overflow = CGFloat(CTLineGetTypographicBounds(fitted, nil, nil, nil)) - maxWidth
                        guard overflow > 0, limit - overflow > 1,
                              let narrower = CTLineCreateTruncatedLine(rest, Double(limit - overflow), truncation, token) else { break }
                        limit -= overflow
                        fitted = narrower
                    }
                    line = fitted
                    truncated = true
                    index = text.length
                } else {
                    line = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: count), 100)
                    index += count
                }
            } else if !wrapsBeforeTruncating, lines.count + 1 == lineLimit {
                let original = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: text.length - index), 0)
                let result = TextSystem.truncate(original, maxWidth: maxWidth, truncation: truncation) {
                    let colorIndex = min(text.length - 1, index + max(1, CTTypesetterSuggestClusterBreak(typesetter, index, Double(maxWidth))) - 1)
                    let color = text.attribute(.foregroundColor, at: colorIndex, effectiveRange: nil) ?? NSColor.black
                    return CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: color, TextBox.truncationTokenKey: true]))
                }
                line = result.line
                truncated = result.truncated
                index = text.length
            } else {
                let suggested = CTTypesetterSuggestLineBreak(typesetter, index, Double(maxWidth))
                let count = suggested > 0 ? suggested : string.rangeOfComposedCharacterSequence(at: index).length
                if wrapsBeforeTruncating, lines.count + 1 == lineLimit, index + count < text.length {
                    let rest = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: text.length - index), 100)
                    let attributes = text.attributes(at: index + count - 1, effectiveRange: nil)
                    let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
                    guard var result = CTLineCreateTruncatedLine(rest, Double(maxWidth), truncation, token) else { return nil }
                    var limit = maxWidth
                    for _ in 0 ..< 4 {
                        let overflow = CGFloat(CTLineGetTypographicBounds(result, nil, nil, nil)) - maxWidth
                        guard overflow > 0, limit - overflow > 1, let narrower = CTLineCreateTruncatedLine(rest, Double(limit - overflow), truncation, token) else { break }
                        limit -= overflow
                        result = narrower
                    }
                    line = result
                    truncated = true
                    index = text.length
                } else {
                    line = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: index, length: count), 100)
                    index += count
                }
            }
            width = max(width, ceil(TextSystem.attributedLineWidth(line)))
            lines.append(line)
        }

        guard !lines.isEmpty else { return nil }
        let origins = lines.enumerated().map { index, line in
            let flush: Double
            switch alignment {
            case .leading:
                flush = 0
            case .center:
                flush = 0.5
            case .trailing:
                flush = 1
            case .natural, .naturalTrailing:
                let runs = CTLineGetGlyphRuns(line) as! [CTRun]
                let isRTL: (CTRun) -> Bool = { CTRunGetStatus($0).contains(.rightToLeft) }
                let rightAligned = mode == .standard && !wrapsBeforeTruncating && index + 1 == lineLimit ? TextSystem.attributedLineContainsRightToLeftRuns(line) : runs.first.map(isRTL) ?? false
                flush = (rightAligned == (alignment == .natural)) ? 1 : 0
            }
            let x = mode == .standard && !wrapsBeforeTruncating && flush == 0 && alignment != .naturalTrailing ? 0 : CGFloat(CTLineGetPenOffsetForFlush(line, flush, Double(width)))
            return CGPoint(x: x, y: CGFloat(index) * (lineHeight + spacing) + lineHeight - spacing * 2 + lift)
        }
        let size = CGSize(width: width, height: CGFloat(lines.count) * (lineHeight + spacing))
        return Shaped(lines: lines, origins: origins, size: size, lineHeight: lineHeight, truncated: truncated)
    }

}

extension TextSystem {
    public static func prepareSingleLine(_ text: NSAttributedString, maxWidth: CGFloat) -> LoomHostTextLayout? {
        prepareSingleLine(text, maxWidth: maxWidth, centered: true)
    }

    public static func prepareSingleLine(_ text: NSAttributedString, maxWidth: CGFloat, centered: Bool) -> LoomHostTextLayout? {
        guard text.length > 0, maxWidth.isFinite, maxWidth > 0,
              let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { return nil }
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        let untruncated = CTTypesetterCreateLineWithOffset(typesetter, CFRange(location: 0, length: text.length), 0)
        func width(of line: CTLine) -> CGFloat {
            CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
        }
        let line: CTLine
        if width(of: untruncated) > maxWidth {
            let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: text.attributes(at: 0, effectiveRange: nil)))
            line = CTLineCreateTruncatedLine(untruncated, Double(maxWidth), .end, token) ?? token
        } else {
            line = untruncated
        }
        let lineHeight = floor(CTFontGetAscent(font) + CTFontGetDescent(font))
        let spacing = floor(lineHeight * 0.12)
        let size = CGSize(width: ceil(width(of: line)), height: lineHeight + spacing)
        let x = centered ? CGFloat(CTLineGetPenOffsetForFlush(line, 0.5, Double(size.width))) : 0
        let origin = CGPoint(x: x, y: lineHeight - spacing * 2 + LoomTextBaseline.lift(font, lineHeight: lineHeight, spacing: spacing))
        return LoomHostTextLayout(lines: [line], origins: [origin], size: size, lineHeight: lineHeight,
                                  string: text, paletteIdentity: 0, supported: true)
    }

    public typealias AttributedTextAlignment = LoomTextAlignment

    public static func prepareParagraph(_ text: NSAttributedString, maxWidth: CGFloat, centered: Bool) -> LoomHostTextLayout? {
        return shapeAttributedText(text, maxWidth: maxWidth, alignment: centered ? .center : .leading)
    }

    public static func singleLineHeight(for font: NSFont) -> CGFloat {
        let height = floor(CTFontGetAscent(font) + CTFontGetDescent(font))
        return height + floor(height * 0.12)
    }

    static func attributedLineWidth(_ line: CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
    }

    static func truncate(_ original: CTLine, maxWidth: CGFloat, truncation: CTLineTruncationType,
                                 token: () -> CTLine) -> (line: CTLine, truncated: Bool, source: CTLine?) {
        guard attributedLineWidth(original) >= maxWidth else { return (original, false, nil) }
        let ellipsis = token()
        return (CTLineCreateTruncatedLine(original, Double(maxWidth), truncation, ellipsis) ?? ellipsis, true, original)
    }

    static func attributedTruncationInk(_ text: NSAttributedString, near index: Int) -> Int {
        var range = NSRange()
        var position = index
        while position >= 0 {
            if let ink = text.attribute(TextBox.inkKey, at: position, effectiveRange: &range) as? Int { return ink }
            position = range.location - 1
        }
        position = index + 1
        while position < text.length {
            if let ink = text.attribute(TextBox.inkKey, at: position, effectiveRange: &range) as? Int { return ink }
            position = NSMaxRange(range)
        }
        return 0
    }

    static func attributedLineContainsRightToLeftRuns(_ line: CTLine) -> Bool {
        (CTLineGetGlyphRuns(line) as! [CTRun]).contains { CTRunGetStatus($0).contains(.rightToLeft) }
    }

    public static func shapeAttributedText(_ text: NSAttributedString, maxWidth: CGFloat, alignment: AttributedTextAlignment, lineLimit: Int? = nil, truncation: CTLineTruncationType = .end, mode: LoomTextLineMode = .standard, vouchedKeys: Set<String> = []) -> LoomHostTextLayout? {
        guard let shaped = LoomCoreTextBackend.shape(text, maxWidth: maxWidth, alignment: alignment, lineLimit: lineLimit, truncation: truncation, mode: mode) else { return nil }
        return LoomHostTextLayout(lines: shaped.lines, origins: shaped.origins, size: shaped.size, lineHeight: shaped.lineHeight,
                                  string: text, paletteIdentity: 0, supported: true, vouchedKeys: vouchedKeys)
    }
}

enum LoomSpanShaper {
    struct Attributed {
        let text: NSAttributedString
        let links: [(range: NSRange, target: String)]
        let emojis: [(range: NSRange, id: String)]
    }

    static func supports(_ run: LoomRun, underline: Bool = false) -> Bool {
        run.background == nil && run.image == nil && run.quote == nil && !run.spoiler && (underline || !run.underline) && !run.badge && !run.block
    }

    static func attributed(_ rich: LoomRichText, font spec: FontSpec, color: ColorRef?, theme: LoomTheme, resolvesInk: Bool,
                           nativeFont: NSFont? = nil, nativeInk: NSColor? = nil, nativeFaces: LoomCoreTextBackend.NativeFaces? = nil) -> Attributed? {
        let length = rich.string.utf16.count
        let baseFont = nativeFont ?? LoomTextMetrics.font(spec, theme: theme)
        var base: [NSAttributedString.Key: Any] = [.font: baseFont]
        if resolvesInk { base[.foregroundColor] = nativeInk ?? NSColor(cgColor: theme.color(color, default: "text")) ?? NSColor.textColor }
        if rich.runs.isEmpty || (rich.runs.count == 1 && rich.runs[0].isPlain) {
            return Attributed(text: NSAttributedString(string: rich.string, attributes: base), links: [], emojis: [])
        }
        let out = NSMutableAttributedString(string: rich.string, attributes: base)
        var links: [(range: NSRange, target: String)] = []
        var emojis: [(range: NSRange, id: String)] = []
        for run in rich.runs {
            guard supports(run, underline: nativeFaces != nil) else { return nil }
            guard run.location >= 0, run.length > 0, run.length <= length - run.location else { continue }
            let range = run.range
            if let face = nativeFaces?.face(for: run) {
                out.addAttribute(.font, value: face, range: range)
            } else if run.weight != nil || run.mono || run.size != nil || run.code || run.rounded || run.italic || run.fontName != nil {
                var variant = spec
                if let weight = run.weight { variant.weight = weight }
                if run.mono { variant.monospaced = true; variant.digits = nil }
                if let size = run.size {
                    variant.size = CGFloat(size)
                } else if run.code {
                    variant.size = max(1, (variant.size ?? baseFont.pointSize) - 1)
                }
                var font = LoomTextMetrics.font(variant, theme: theme)
                if let name = run.fontName, let named = NSFont(name: name, size: font.pointSize) {
                    font = named
                }
                if run.rounded, #available(macOS 10.15, *), let descriptor = font.fontDescriptor.withDesign(.rounded),
                   let rounded = NSFont(descriptor: descriptor, size: font.pointSize) {
                    font = rounded
                }
                if run.italic {
                    let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
                    font = NSFont(descriptor: descriptor, size: font.pointSize) ?? font
                }
                if font !== baseFont { out.addAttribute(.font, value: font, range: range) }
            }
            if let kern = run.kern { out.addAttribute(.kern, value: CGFloat(kern), range: range) }
            if let id = run.emoji {
                emojis.append((range, id))
                if resolvesInk { out.addAttribute(.foregroundColor, value: NSColor.clear, range: range) }
            } else if let target = run.link {
                links.append((range, target))
                if resolvesInk, let ink = nativeFaces?.ink(run.color ?? .token("link")) {
                    out.addAttribute(.foregroundColor, value: ink, range: range)
                } else if resolvesInk {
                    let ink = run.color.map { theme.color($0, default: "accent") } ?? theme.color(.token("link"), default: "accent")
                    out.addAttribute(.foregroundColor, value: NSColor(cgColor: ink) ?? NSColor.linkColor, range: range)
                }
            } else if resolvesInk, let ink = nativeFaces?.ink(run.color) {
                out.addAttribute(.foregroundColor, value: ink, range: range)
            } else if let ink = run.color, resolvesInk {
                out.addAttribute(.foregroundColor, value: NSColor(cgColor: theme.color(ink, default: "text")) ?? NSColor.textColor, range: range)
            }
            if run.strike, nativeFaces == nil { out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
            if run.underline { out.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
        }
        return Attributed(text: out, links: links, emojis: emojis)
    }
}


extension LoomCoreTextBackend {
    public struct Label: Equatable {
        fileprivate let storage: NSAttributedString

        public init(_ text: String, font: NSFont, color: NSColor? = nil, alignment: NSTextAlignment? = nil, lineBreak: NSLineBreakMode? = nil, kern: CGFloat? = nil) {
            var fields: [NSAttributedString.Key: Any] = [.font: font]
            if let color { fields[.foregroundColor] = color }
            if let alignment {
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = alignment
                if let lineBreak { paragraph.lineBreakMode = lineBreak }
                fields[.paragraphStyle] = paragraph
            }
            if let kern { fields[.kern] = kern }
            storage = NSAttributedString(string: text, attributes: fields)
        }

        public init(input: NSAttributedString) {
            storage = NSAttributedString(attributedString: input)
        }

        init?(spans: Value, theme: LoomTheme) {
            let rich = LoomSpans.parse(spans)
            let source = rich.string as NSString
            let result = NSMutableAttributedString()
            for run in rich.runs where run.location >= 0 && run.length > 0 && run.range.upperBound <= source.length {
                let font = NSFont.systemFont(ofSize: CGFloat(run.size ?? 13), weight: LoomTheme.weight(run.weight ?? "regular"))
                let ink = NSColor(cgColor: theme.color(run.color, default: "text")) ?? .textColor
                result.append(Label(source.substring(with: run.range), font: font, color: ink).storage)
            }
            guard result.length > 0 else { return nil }
            storage = result
        }

        public var string: String { storage.string }
        public var length: Int { storage.length }
        public var typesetter: CTTypesetter { CTTypesetterCreateWithAttributedString(storage) }

        public func layout(width: CGFloat, lineLimit: Int? = nil, alignment: LoomTextAlignment = .leading, truncation: CTLineTruncationType = .end) -> LoomHostTextLayout? {
            TextSystem.shapeAttributedText(storage, maxWidth: width, alignment: alignment, lineLimit: lineLimit, truncation: truncation)
        }

        public func replacingForeground(withAttribute key: String) -> Self {
            guard storage.length > 0, let color = storage.attribute(.init(key), at: 0, effectiveRange: nil) else { return self }
            let result = NSMutableAttributedString(attributedString: storage)
            result.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: result.length))
            return Self(input: result)
        }

        public static func spans(_ spans: Value, font: FontSpec, color: ColorRef? = nil, theme: LoomTheme) -> Self? {
            let rich = LoomSpans.parse(spans)
            guard !rich.string.isEmpty, let shaped = LoomSpanShaper.attributed(rich, font: font, color: color, theme: theme, resolvesInk: true) else { return nil }
            return Self(storage: shaped.text)
        }

        public func replacingForeground(_ color: NSColor) -> Self {
            let result = NSMutableAttributedString(attributedString: storage)
            result.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: result.length))
            return Self(input: result)
        }

        public func singleLine(maxWidth: CGFloat) -> LoomHostTextLayout? {
            TextSystem.prepareSingleLine(storage, maxWidth: maxWidth)
        }

        public func hostLayout(
            lines: [CTLine], origins: [CGPoint], size: CGSize, lineHeight: CGFloat, paletteIdentity: Int,
            fills: [(rect: CGRect, color: CGColor)] = [], spoilers: [(range: NSRange, rect: CGRect)] = [],
            spoilerColor: CGColor? = nil, emojis: [(range: NSRange, id: String, rect: CGRect)] = [],
            lineFills: [[(rect: CGRect, color: CGColor)]] = [], onSpoilerReveal: (() -> Void)? = nil
        ) -> LoomHostTextLayout? {
            LoomHostTextLayout(lines: lines, origins: origins, size: size, lineHeight: lineHeight, string: storage,
                               paletteIdentity: paletteIdentity, supported: lines.count == origins.count,
                               fills: fills, vouchedKeys: [kCTRunDelegateAttributeName as String], spoilers: spoilers,
                               spoilerColor: spoilerColor, emojis: emojis, lineFills: lineFills, onSpoilerReveal: onSpoilerReveal)
        }

        public var size: CGSize { storage.size() }
        public var line: CTLine { CTLineCreateWithAttributedString(storage) }
        public var firstFont: NSFont? { storage.length == 0 ? nil : storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont }
        public var firstColor: NSColor? { storage.length == 0 ? nil : storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor }
        public var bridged: NSAttributedString { storage }
        public func draw(at point: CGPoint) { storage.draw(at: point) }
        public func draw(in rect: CGRect) { storage.draw(in: rect) }
    }

    public final class LabelLayout {
        public let label: Label
        public let lineLimit: Int
        public let truncation: CTLineTruncationType
        public let width: CGFloat
        public let alignment: LoomTextAlignment
        public let lines: [CTLine]
        public let origins: [CGPoint]
        public let size: CGSize
        public let lineHeight: CGFloat

        public init(_ label: Label, lineLimit: Int = 1, truncation: CTLineTruncationType = .end, width: CGFloat = .greatestFiniteMagnitude, alignment: LoomTextAlignment = .leading) {
            self.label = label
            self.lineLimit = lineLimit
            self.truncation = truncation
            self.width = width
            self.alignment = alignment
            let shaped = LoomCoreTextBackend.shape(label.storage, maxWidth: width, alignment: alignment, lineLimit: lineLimit, truncation: truncation, alignsToSystemBaseline: false)
            lines = shaped?.lines ?? []
            origins = shaped?.origins ?? []
            size = shaped?.size ?? .zero
            lineHeight = shaped?.lineHeight ?? 0
        }

        public static func reusing(_ previous: LabelLayout?, _ label: Label, lineLimit: Int = 1, truncation: CTLineTruncationType = .end, width: CGFloat = .greatestFiniteMagnitude, alignment: LoomTextAlignment = .leading) -> LabelLayout {
            if let previous, previous.lineLimit == lineLimit, previous.truncation == truncation, previous.width == width, previous.alignment == alignment, previous.label == label {
                return previous
            }
            return LabelLayout(label, lineLimit: lineLimit, truncation: truncation, width: width, alignment: alignment)
        }

        public var numberOfLines: Int { lines.count }

        public var firstLine: (line: CTLine, frame: CGRect)? {
            guard let line = lines.first, let origin = origins.first else { return nil }
            return (line, CGRect(x: 0, y: origin.y, width: ceil(TextSystem.attributedLineWidth(line)), height: lineHeight))
        }

        public var firstLineWidth: CGFloat { firstLine?.frame.width ?? 0 }

        public func penOffset(_ line: CTLine, width: CGFloat) -> CGFloat {
            CGFloat(CTLineGetPenOffsetForFlush(line, alignment == .center ? 0.5 : 0, Double(width)))
        }
    }

    public static func line(_ text: String, font: NSFont? = nil, color: NSColor? = nil, fromContext: Bool = false) -> CTLine {
        var fields: [NSAttributedString.Key: Any] = [:]
        if let font { fields[.font] = font }
        if let color { fields[.foregroundColor] = color }
        if fromContext { fields[.init(kCTForegroundColorFromContextAttributeName as String)] = true }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: fields))
    }

    static func ink(_ attributes: NSDictionary) -> Any? {
        attributes[kCTForegroundColorAttributeName] ?? attributes[NSAttributedString.Key.foregroundColor.rawValue]
    }

    public static func glyphColor(_ run: CTRun) -> CGColor? {
        guard let value = ink(CTRunGetAttributes(run) as NSDictionary) else { return nil }
        if let color = value as? NSColor { return color.cgColor }
        return CFGetTypeID(value as CFTypeRef) == CGColor.typeID ? (value as! CGColor) : nil
    }
}

extension LoomCoreTextBackend.Label {
    public struct Span {
        public var text: String
        public var font: NSFont?
        public var color: NSColor?
        public var background: NSColor?
        public var underline = false
        public var strikethrough = false
        public var baseline: Double?
        public var link: String?
        public var attachment: NSTextAttachment?
        public var metrics: CTRunDelegate?
        public var alignment: NSTextAlignment?
        public var underlineStyle: Int?
        public var strikeStyle: Int?
        public var inkFromContext = false
        public var identity: Int?

        public init(_ text: String, font: NSFont?, color: NSColor? = nil, underline: Bool = false) {
            self.color = color
            self.underline = underline
            self.text = text
            self.font = font
        }

        public func replacingText(_ text: String, font: NSFont? = nil) -> Self {
            var result = self
            result.text = text
            if let font { result.font = font }
            return result
        }
    }

    public func apply(to field: NSTextField) {
        field.attributedStringValue = storage
    }

    public var framesetter: CTFramesetter { CTFramesetterCreateWithAttributedString(storage) }

    public func draw(in rect: CGRect, options: NSString.DrawingOptions) {
        storage.draw(with: rect, options: options)
    }

    public init(spans: [Span], color: NSColor? = .labelColor) {
        let result = NSMutableAttributedString()
        for span in spans where !span.text.isEmpty {
            var fields: [NSAttributedString.Key: Any] = [:]
            fields[.font] = span.font
            if span.inkFromContext {
                fields[.init(kCTForegroundColorFromContextAttributeName as String)] = true
            } else {
                fields[.foregroundColor] = span.color ?? color
            }
            fields[.init("LoomSpanIdentity")] = span.identity
            if let alignment = span.alignment {
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = alignment
                fields[.paragraphStyle] = paragraph
            }
            fields[.underlineStyle] = span.underlineStyle
            fields[.strikethroughStyle] = span.strikeStyle
            fields[.backgroundColor] = span.background
            fields[.baselineOffset] = span.baseline
            fields[.link] = span.link
            fields[.attachment] = span.attachment
            fields[.init(kCTRunDelegateAttributeName as String)] = span.metrics
            if span.underline { fields[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if span.strikethrough { fields[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            result.append(NSAttributedString(string: span.text, attributes: fields))
        }
        storage = result
    }

    public func fitting(width: CGFloat) -> (label: Self, truncated: Bool) {
        guard storage.length > 0, width > 0 else { return (self, storage.length > 0) }
        guard CTLineGetTypographicBounds(line, nil, nil, nil) > width else { return (self, false) }
        let tail = Self(input: NSAttributedString(string: "\u{2026}", attributes: storage.attributes(at: storage.length - 1, effectiveRange: nil)))
        let remaining = width - CTLineGetTypographicBounds(tail.line, nil, nil, nil)
        guard remaining > 0 else { return (tail, true) }
        let count = CTTypesetterSuggestClusterBreak(CTTypesetterCreateWithAttributedString(storage), 0, remaining)
        guard count > 0 else { return (tail, true) }
        let prefix = storage.attributedSubstring(from: NSRange(location: 0, length: min(count, storage.length)))
        let result = NSMutableAttributedString(attributedString: prefix)
        result.append(tail.storage)
        return (Self(input: result), true)
    }
}

extension LoomCoreTextBackend {
    static func wordRange(_ text: String, at index: Int) -> NSRange {
        NSAttributedString(string: text).doubleClick(at: index)
    }

    struct DigitSource {
        private let attributed: NSAttributedString
        private static let fromContext = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)

        init(box: TextBox, line: CTLine, color: CGColor) {
            let fromContext = Self.fromContext
            func applyFallbackInk(_ attributes: inout [NSAttributedString.Key: Any]) {
                if attributes[fromContext] != nil || attributes[.foregroundColor] == nil {
                    attributes[fromContext] = nil
                    attributes[.foregroundColor] = color
                }
            }

            let reconstructed = NSMutableAttributedString(string: box.string as String)
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let r = CTRunGetStringRange(run)
                let range = NSRange(location: r.location, length: r.length)
                guard range.length > 0, NSMaxRange(range) <= reconstructed.length else { continue }
                var attributes: [NSAttributedString.Key: Any] = [:]
                for (k, v) in CTRunGetAttributes(run) as NSDictionary {
                    guard let key = k as? String else { continue }
                    attributes[NSAttributedString.Key(key)] = v
                }
                applyFallbackInk(&attributes)
                reconstructed.setAttributes(attributes, range: range)
            }
            attributed = reconstructed
        }

        private static func clear(_ text: NSMutableAttributedString, _ range: NSRange) {
            text.removeAttribute(fromContext, range: range)
            text.addAttribute(.foregroundColor, value: NSColor.clear.cgColor, range: range)
        }

        func excluding(_ indices: [Int]) -> CTLine {
            let rest = NSMutableAttributedString(attributedString: attributed)
            for index in indices { Self.clear(rest, NSRange(location: index, length: 1)) }
            return CTLineCreateWithAttributedString(rest)
        }

        func variants(at index: Int, through last: Int) -> (font: CTFont?, cacheIndex: Int, lines: [CTLine]) {
            var run = NSRange()
            let glyphAttributes = attributed.attributes(at: index, effectiveRange: &run)
            let font: CTFont? = glyphAttributes[.font].flatMap { CFGetTypeID($0 as CFTypeRef) == CTFontGetTypeID() ? ($0 as! CTFont) : nil }
            let lines = (0...last).map { CTLineCreateWithAttributedString(NSAttributedString(string: String($0), attributes: glyphAttributes)) }
            return (font, run.location, lines)
        }
    }
}

extension LoomCoreTextBackend {
    struct Style {
        fileprivate var fields: [NSAttributedString.Key: Any]

        init(font: NSFont) {
            fields = [.font: font, .init(kCTForegroundColorFromContextAttributeName as String): true]
        }

        mutating func apply(_ key: TextKey, font: NSFont) {
            if key.kern != 0 { fields[.kern] = key.kern }
            if key.strike, key.legacyStrike {
                fields[LoomLegacyStrike.key] = LoomLegacyStrike.cap(font)
            } else if key.strike {
                fields[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if key.underline { fields[TextBox.underlineKey] = true }
        }

        var font: NSFont? { fields[.font] as? NSFont }

        var plain: Bool {
            fields.count == 2 && fields[.init(kCTForegroundColorFromContextAttributeName as String)] != nil
        }

        func label(_ text: String) -> Label {
            Label(storage: NSAttributedString(string: text, attributes: fields))
        }

        mutating func setInk(_ index: Int, color: NSColor?) {
            fields.removeValue(forKey: .init(kCTForegroundColorFromContextAttributeName as String))
            fields[.foregroundColor] = color
            fields[TextBox.inkKey] = index
        }

        var truncationToken: CTLine {
            var token = fields
            token[TextBox.truncationTokenKey] = true
            return CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: token))
        }
    }

    static func markdown(_ md: LoomMarkdown, key k: TextKey, style: Style, theme: LoomTheme, inks: inout [TextInk]) -> Label {
        let rich = NSMutableAttributedString(string: md.string, attributes: style.fields)
        if !md.bold.isEmpty {
            var spec = k.font
            spec.weight = k.markdown
            let bold = theme.font(spec)
            for r in md.bold { rich.addAttribute(.font, value: bold, range: r) }
        }
        if !k.linkWeight.isEmpty, !md.links.isEmpty {
            var spec = k.font
            spec.weight = k.linkWeight
            let font = theme.font(spec)
            for l in md.links { rich.addAttribute(.font, value: font, range: l.range) }
        }
        if !md.links.isEmpty || (k.boldInk != nil && !md.bold.isEmpty) {
            let all = NSRange(location: 0, length: rich.length)
            rich.removeAttribute(NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String), range: all)
            rich.addAttribute(.foregroundColor, value: NSColor(cgColor: theme.color(k.ink, default: "text")) ?? NSColor.textColor, range: all)
            rich.addAttribute(TextBox.inkKey, value: TextSystem.ink(k.ink, "text", &inks), range: all)
            let link = NSColor(cgColor: theme.color(k.linkInk ?? .token("link"), default: "accent")) ?? NSColor.linkColor
            if let boldInk = k.boldInk, let color = NSColor(cgColor: theme.color(boldInk, default: "text")) {
                let index = TextSystem.ink(boldInk, "text", &inks)
                for r in md.bold {
                    rich.addAttribute(.foregroundColor, value: color, range: r)
                    rich.addAttribute(TextBox.inkKey, value: index, range: r)
                }
            }
            if !md.links.isEmpty {
                let index = TextSystem.ink(k.linkInk ?? .token("link"), "accent", &inks)
                for l in md.links {
                    rich.addAttribute(.foregroundColor, value: link, range: l.range)
                    rich.addAttribute(TextBox.inkKey, value: index, range: l.range)
                }
            }
        }
        return Label(storage: rich)
    }

    static func richLabel(_ rich: LoomRichText, _ k: TextKey, _ style: Style, _ baseFont: NSFont, theme: LoomTheme, scale: CGFloat) -> (label: Label, backgrounds: [(range: NSRange, color: CGColor, ascent: CGFloat, descent: CGFloat, badge: Bool, block: Bool, pad: CGFloat)], backgroundInks: [ColorRef], inks: [TextInk], hiddenBackground: Bool) {
        let out = NSMutableAttributedString(string: rich.string, attributes: style.fields)
        let all = NSRange(location: 0, length: out.length)
        var backgrounds: [(range: NSRange, color: CGColor, ascent: CGFloat, descent: CGFloat, badge: Bool, block: Bool, pad: CGFloat)] = []
        var backgroundInks: [ColorRef] = []
        var inks: [TextInk] = []
        var hiddenBackground = false
        let colored = rich.runs.contains { $0.color != nil || $0.link != nil || $0.emoji != nil || $0.image != nil }
        if colored {
            out.removeAttribute(NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String), range: all)
            out.addAttribute(.foregroundColor, value: NSColor(cgColor: theme.color(k.ink, default: "text")) ?? NSColor.textColor, range: all)
            out.addAttribute(TextBox.inkKey, value: TextSystem.ink(k.ink, "text", &inks), range: all)
        }
        for run in rich.runs where NSMaxRange(run.range) <= out.length {
            var font = baseFont
            if let style = run.style, let styled = theme.nativeFont(FontSpec(style: style, size: run.size.map { CGFloat($0) }, weight: run.weight)) {
                font = styled
            } else if run.weight != nil || run.mono || run.size != nil || run.code {
                var spec = k.font
                if let w = run.weight { spec.weight = w }
                if run.mono { spec.monospaced = true; spec.digits = nil }
                if let size = run.size { spec.size = CGFloat(size) } else if run.code { spec.size = max(1, (spec.size ?? theme.font(k.font).pointSize) - 1) }
                font = theme.font(spec)
            }
            if let name = run.fontName, let named = NSFont(name: name, size: font.pointSize) {
                font = named
            }
            if run.style == nil || font === baseFont, run.rounded, #available(macOS 10.15, *), let d = font.fontDescriptor.withDesign(.rounded), let r = NSFont(descriptor: d, size: font.pointSize) {
                font = r
            }
            if run.style == nil || font === baseFont, run.italic {
                let d = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
                font = NSFont(descriptor: d, size: font.pointSize) ?? font
            }
            if font !== baseFont { out.addAttribute(.font, value: font, range: run.range) }
            if let kern = run.kern { out.addAttribute(.kern, value: CGFloat(kern), range: run.range) }
            if let name = run.image {
                out.addAttribute(.foregroundColor, value: NSColor.clear, range: run.range)
                out.removeAttribute(TextBox.inkKey, range: run.range)
                if let image = theme.images?(name) {
                    let placeholder = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(out.attributedSubstring(from: run.range)), nil, nil, nil)
                    out.addAttribute(.kern, value: CGFloat(image.width) / theme.resolvedImageScale(fallback: scale) - CGFloat(placeholder), range: run.range)
                }
            } else if run.emoji != nil {
                out.addAttribute(.foregroundColor, value: NSColor.clear, range: run.range)
                out.removeAttribute(TextBox.inkKey, range: run.range)
            } else if let c = run.color {
                out.addAttribute(.foregroundColor, value: NSColor(cgColor: theme.color(c, default: "text")) ?? NSColor.textColor, range: run.range)
                out.addAttribute(TextBox.inkKey, value: TextSystem.ink(c, "text", &inks), range: run.range)
            } else if run.link != nil {
                out.addAttribute(.foregroundColor, value: NSColor(cgColor: theme.color(k.linkInk ?? .token("link"), default: "accent")) ?? NSColor.linkColor, range: run.range)
                out.addAttribute(TextBox.inkKey, value: TextSystem.ink(k.linkInk ?? .token("link"), "accent", &inks), range: run.range)
            }
            if run.strike { out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: run.range) }
            if run.underline { out.addAttribute(TextBox.underlineKey, value: true, range: run.range) }
            if let bg = run.background, !bg.isLiteral, (theme.colorOrNil(bg)?.alpha ?? 0) == 0 { hiddenBackground = true }
            if let bg = run.background, let color = theme.colorOrNil(bg), color.alpha > 0 {
                let pad = run.backgroundPadding.map { CGFloat($0) } ?? TextBox.codePad
                backgrounds.append((run.range, color, CTFontGetAscent(font), CTFontGetDescent(font), run.badge, run.block, pad))
                backgroundInks.append(bg)
                if run.badge || run.block || pad == 0 { continue }
                let last = NSRange(location: NSMaxRange(run.range) - 1, length: 1)
                out.addAttribute(.kern, value: CGFloat(run.kern ?? 0) + pad, range: last)
                if run.location > 0 {
                    let before = NSRange(location: run.location - 1, length: 1)
                    let k0 = (out.attribute(.kern, at: before.location, effectiveRange: nil) as? CGFloat) ?? 0
                    out.addAttribute(.kern, value: k0 + pad, range: before)
                }
            }
        }
        return (Label(storage: out), backgrounds, backgroundInks, inks, hiddenBackground)
    }

}

extension LoomCoreTextBackend.Label {
    fileprivate init(storage: NSAttributedString) {
        self.storage = storage
    }

    func collectInks(_ used: inout Set<Int>, limit: Int) {
        storage.enumerateAttribute(TextBox.inkKey, in: NSRange(location: 0, length: length), options: .longestEffectiveRangeNotRequired) { value, _, _ in
            if let index = value as? Int, index < limit { used.insert(index) }
        }
    }

    func truncationInk(near index: Int) -> Int {
        TextSystem.attributedTruncationInk(storage, near: index)
    }

    func extractingStrikes(base: NSFont) -> (Self, [LoomLegacyStrike]) {
        let (result, strikes) = LoomLegacyStrike.extract(storage, base: base)
        return (Self(storage: result), strikes)
    }

    var hasStrike: Bool {
        var range = NSRange()
        while NSMaxRange(range) < storage.length {
            let index = NSMaxRange(range)
            if storage.attribute(.strikethroughStyle, at: index, effectiveRange: &range) != nil { return true }
        }
        return false
    }
}
