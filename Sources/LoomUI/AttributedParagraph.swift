import AppKit
import CoreText

extension TextSystem {
    public struct AttributedParagraphOptions {
        public enum Rules {
            case paragraph
            case textView
        }

        public struct Cutouts {
            public var topLeading: CGSize?
            public var topTrailing: CGSize?
            public var bottomTrailing: CGSize?

            public init(topLeading: CGSize? = nil, topTrailing: CGSize? = nil, bottomTrailing: CGSize? = nil) {
                self.topLeading = topLeading
                self.topTrailing = topTrailing
                self.bottomTrailing = bottomTrailing
            }
        }

        public var rules = Rules.paragraph
        public var lineLimit: Int?
        public var lineSpacing: CGFloat?
        public var defaultFont: NSFont?
        public var cutouts = Cutouts()
        public var truncation = CTLineTruncationType.end
        public var truncationToken: NSAttributedString?
        public var truncationColor: NSColor?
        public var penFlush: CGFloat = 0
        public var baselineOffset: CGFloat = 0
        public var glyphOffset: CGFloat = 0
        public var rightToLeftBlockInset: CGFloat = 28
        public var fillsWidth = false
        public var embeddedPixelScale: CGFloat?

        public init() {}
    }

    public struct AttributedParagraph {
        public let text: NSAttributedString
        let typesetter: CTTypesetter
        let blocks: [AttributedParagraphBlock]
        let embeddedRanges: [NSRange]
        let underlineRanges: [NSRange]
        let undecoratedRanges: [NSRange]
        let hasDecorations: Bool

        public init(_ source: NSAttributedString, blocks: [AttributedParagraphBlock] = [], embeddedRanges: [NSRange] = [],
                    underlineRanges: [NSRange] = [], undecoratedRanges: [NSRange] = []) {
            let text = Self.hidingEmbeddedGlyphs(in: source, ranges: embeddedRanges)
            let hasStrikethrough = Self.contains(.strikethroughStyle, in: text)
            typesetter = CTTypesetterCreateWithAttributedString(hasStrikethrough ? Self.removingStrikethrough(from: text) : text)
            hasDecorations = hasStrikethrough || !embeddedRanges.isEmpty || !underlineRanges.isEmpty || Self.contains(.underlineStyle, in: text)
            self.text = text
            self.blocks = blocks
            self.embeddedRanges = embeddedRanges
            self.underlineRanges = underlineRanges
            self.undecoratedRanges = undecoratedRanges
        }

        init(unmodified text: NSAttributedString, blocks: [AttributedParagraphBlock]) {
            self.text = text
            self.blocks = blocks
            typesetter = CTTypesetterCreateWithAttributedString(text)
            embeddedRanges = []
            underlineRanges = []
            undecoratedRanges = []
            hasDecorations = false
        }

        public func shape(width: CGFloat, options: AttributedParagraphOptions = .init()) -> AttributedParagraphShape {
            guard text.length > 0, width.isFinite || options.rules == .textView,
                  let font = (text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) ?? options.defaultFont else {
                var empty = AttributedParagraphShape(options: options)
                if options.fillsWidth { empty.size.width = max(0, width) }
                return empty
            }
            var shaper = AttributedParagraphShaper(paragraph: self, width: width, font: font, options: options)
            return shaper.shape()
        }

        func block(at location: Int) -> AttributedParagraphBlock? {
            blocks.first { NSLocationInRange(location, $0.range) }
        }

        private static func contains(_ key: NSAttributedString.Key, in text: NSAttributedString) -> Bool {
            var found = false
            text.enumerateAttribute(key, in: NSRange(location: 0, length: text.length), options: .longestEffectiveRangeNotRequired) { value, _, stop in
                guard value != nil else { return }
                found = true
                stop.pointee = true
            }
            return found
        }

        private static func hidingEmbeddedGlyphs(in source: NSAttributedString, ranges: [NSRange]) -> NSAttributedString {
            guard !ranges.isEmpty else { return source.copy() as! NSAttributedString }
            let text = NSMutableAttributedString(attributedString: source)
            for range in ranges { text.addAttribute(.foregroundColor, value: NSColor.clear, range: range) }
            return text
        }

        private static func removingStrikethrough(from text: NSAttributedString) -> NSAttributedString {
            let result = NSMutableAttributedString(attributedString: text)
            result.removeAttribute(.strikethroughStyle, range: NSRange(location: 0, length: result.length))
            return result
        }
    }
}
