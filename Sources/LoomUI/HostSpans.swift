import AppKit
import CoreText
import LoomCore

public enum LoomTextMetrics {
    public typealias HostFonts = (_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont

    private static let lock = NSLock()
    private static var fonts: [FontSpec: NSFont] = [:]
    private static var hostFonts: HostFonts?
    private static var revision = 0
    private static let fontLimit = 64

    public static func setHostFonts(_ provider: HostFonts?) {
        lock.lock()
        hostFonts = provider
        revision += 1
        fonts.removeAll(keepingCapacity: true)
        lock.unlock()
        LoomTextMeasure.setHostFont(provider)
    }

    static func hostFont(size: CGFloat, weight: NSFont.Weight) -> NSFont? {
        lock.lock()
        let provider = hostFonts
        lock.unlock()
        return provider?(size, weight)
    }

    public static var fontsRevision: Int {
        lock.lock()
        defer { lock.unlock() }
        return revision
    }

    static func font(_ spec: FontSpec, theme: LoomTheme? = nil) -> NSFont {
        guard spec.style == nil, let size = spec.size else { return (theme ?? .light).font(spec) }
        lock.lock()
        if let font = fonts[spec] {
            lock.unlock()
            return font
        }
        let provider = spec.monospaced == true || spec.digits == true || (spec.designName != nil && spec.designName != "app") || spec.featureSet != 0 ? nil : hostFonts
        let resolvedRevision = revision
        lock.unlock()
        let font = provider.map { $0(size, LoomTheme.weight(spec.weight ?? "regular")) } ?? LoomTheme.light.font(spec)
        lock.lock()
        if revision == resolvedRevision {
            if fonts.count >= fontLimit { fonts.removeAll(keepingCapacity: true) }
            fonts[spec] = font
        }
        lock.unlock()
        return font
    }

    public static func width(_ text: String, font spec: FontSpec, trailingWhitespace: Bool = true) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(spec)]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        return CGFloat(trailingWhitespace ? width : width - CTLineGetTrailingWhitespaceWidth(line))
    }

    public static func drawingSize(_ text: String, font spec: FontSpec) -> CGSize {
        NSAttributedString(string: text, attributes: [.font: font(spec)]).size()
    }

    public static func containerSize(_ text: String, font spec: FontSpec, width: CGFloat = .greatestFiniteMagnitude) -> CGSize {
        let storage = NSTextStorage(string: text, attributes: [.font: font(spec)])
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        let manager = NSLayoutManager()
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.glyphRange(forBoundingRect: CGRect(origin: .zero, size: container.size), in: container)
        return manager.usedRect(for: container).size
    }

    public static func hostSize(_ text: String, font spec: FontSpec, maxWidth: CGFloat = .greatestFiniteMagnitude, lineLimit: Int? = nil) -> CGSize {
        let string = NSAttributedString(string: text, attributes: [.font: font(spec)])
        return TextSystem.shapeAttributedText(string, maxWidth: maxWidth, alignment: .natural, lineLimit: lineLimit)?.size ?? .zero
    }

    public static func lineHeight(_ spec: FontSpec) -> CGFloat {
        let font = font(spec)
        return floor(CTFontGetAscent(font) + CTFontGetDescent(font))
    }

    public static func singleLineHeight(_ spec: FontSpec) -> CGFloat {
        TextSystem.singleLineHeight(for: font(spec))
    }

    public static func lineFrames(_ text: LoomRichText, font spec: FontSpec, width: CGFloat, lineLimit: Int? = nil) -> [CGRect] {
        guard let string = LoomSpanShaper.attributed(text, font: spec, color: nil, theme: .light, resolvesInk: false) else { return [] }
        return TextSystem.shapeAttributedParagraph(string.text, width: width, lineLimit: lineLimit).lines.map(\.frame)
    }

    public static func lineFrames(_ text: String, font spec: FontSpec, width: CGFloat, lineLimit: Int? = nil) -> [CGRect] {
        lineFrames(LoomRichText(string: text, runs: []), font: spec, width: width, lineLimit: lineLimit)
    }
}

enum LoomSpanShaper {
    struct Attributed {
        let text: NSAttributedString
        let links: [(range: NSRange, target: String)]
        let emojis: [(range: NSRange, id: String)]
    }

    static func supports(_ run: LoomRun) -> Bool {
        run.background == nil && run.image == nil && run.quote == nil && !run.spoiler && !run.underline && !run.badge && !run.block
    }

    static func attributed(_ rich: LoomRichText, font spec: FontSpec, color: ColorRef?, theme: LoomTheme, resolvesInk: Bool) -> Attributed? {
        let length = rich.string.utf16.count
        let baseFont = LoomTextMetrics.font(spec, theme: theme)
        var base: [NSAttributedString.Key: Any] = [.font: baseFont]
        if resolvesInk { base[.foregroundColor] = NSColor(cgColor: theme.color(color, default: "text")) ?? NSColor.textColor }
        let out = NSMutableAttributedString(string: rich.string, attributes: base)
        var links: [(range: NSRange, target: String)] = []
        var emojis: [(range: NSRange, id: String)] = []
        for run in rich.runs {
            guard supports(run) else { return nil }
            guard run.location >= 0, run.length > 0, NSMaxRange(run.range) <= length else { continue }
            let range = run.range
            if run.weight != nil || run.mono || run.size != nil || run.code || run.rounded || run.italic || run.fontName != nil {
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
                if resolvesInk {
                    let ink = run.color.map { theme.color($0, default: "accent") } ?? theme.color(.token("link"), default: "accent")
                    out.addAttribute(.foregroundColor, value: NSColor(cgColor: ink) ?? NSColor.linkColor, range: range)
                }
            } else if let ink = run.color, resolvesInk {
                out.addAttribute(.foregroundColor, value: NSColor(cgColor: theme.color(ink, default: "text")) ?? NSColor.textColor, range: range)
            }
            if run.strike { out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
        }
        return Attributed(text: out, links: links, emojis: emojis)
    }
}

extension TextSystem {
    public static func attributedSpans(_ spans: Value, font: FontSpec, color: ColorRef? = nil, theme: LoomTheme) -> NSAttributedString? {
        let rich = LoomSpans.parse(spans)
        guard !rich.string.isEmpty else { return nil }
        return LoomSpanShaper.attributed(rich, font: font, color: color, theme: theme, resolvesInk: true)?.text
    }

    public static func shapeSpans(_ text: LoomRichText, font: FontSpec, color: ColorRef? = nil, theme: LoomTheme, maxWidth: CGFloat,
                                  alignment: AttributedTextAlignment = .natural, lineLimit: Int? = nil) -> LoomHostTextLayout? {
        guard let attributed = LoomSpanShaper.attributed(text, font: font, color: color, theme: theme, resolvesInk: true),
              let shaped = shapeAttributedText(attributed.text, maxWidth: maxWidth, alignment: alignment, lineLimit: lineLimit) else { return nil }
        let emojis = attributed.emojis.compactMap { emoji in
            shaped.embeddedRect(for: emoji.range).map { (range: emoji.range, id: emoji.id, rect: $0) }
        }
        guard let layout = LoomHostTextLayout(lines: shaped.lines, origins: shaped.origins, size: shaped.size, lineHeight: shaped.lineHeight,
                                              string: attributed.text, paletteIdentity: theme.identity, supported: true,
                                              emojis: emojis) else { return nil }
        return attributed.links.isEmpty ? layout : layout.withLinks(attributed.links, paletteIdentity: theme.identity)
    }

    public static func shapeSpans(_ text: String, font: FontSpec, color: ColorRef? = nil, theme: LoomTheme, maxWidth: CGFloat,
                                  alignment: AttributedTextAlignment = .natural, lineLimit: Int? = nil) -> LoomHostTextLayout? {
        shapeSpans(LoomRichText(string: text, runs: []), font: font, color: color, theme: theme, maxWidth: maxWidth, alignment: alignment, lineLimit: lineLimit)
    }
}

public struct LoomHostTextPublication {
    public let size: CGSize
    public let spans: Value
}

extension LoomHostText {
    @discardableResult
    public func publish(_ id: String, spans: Value, font: FontSpec, color: ColorRef? = nil, theme: LoomTheme, maxWidth: CGFloat,
                        alignment: TextSystem.AttributedTextAlignment = .natural, lineLimit: Int? = nil, fixedColors: Bool = true) -> LoomHostTextPublication? {
        let rich = LoomSpans.parse(spans)
        guard !rich.string.isEmpty, let layout = TextSystem.shapeSpans(rich, font: font, color: color, theme: theme, maxWidth: maxWidth,
                                                                         alignment: alignment, lineLimit: lineLimit) else {
            unregister(id)
            return nil
        }
        let generation = register(id, fixedColors ? layout.withFixedColors() : layout)
        return LoomHostTextPublication(size: layout.size, spans: LoomHostText.spans(id: id, generation: generation, text: rich.string))
    }
}
