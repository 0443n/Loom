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
        let shapedText: NSAttributedString
        let blocks: AttributedParagraphBlocks
        let embeddedRanges: [NSRange]
        let underlineRanges: [NSRange]
        let undecoratedRanges: [NSRange]
        let hasDecorations: Bool

        public init(_ source: NSAttributedString, blocks: [AttributedParagraphBlock] = [], embeddedRanges: [NSRange] = [],
                    underlineRanges: [NSRange] = [], undecoratedRanges: [NSRange] = []) {
            let text = Self.hidingEmbeddedGlyphs(in: source, ranges: embeddedRanges)
            let (hasStrikethrough, hasUnderline) = Self.strikethroughAndUnderline(in: text)
            shapedText = hasStrikethrough ? Self.removingStrikethrough(from: text) : text
            hasDecorations = hasStrikethrough || !embeddedRanges.isEmpty || !underlineRanges.isEmpty || hasUnderline
            self.text = text
            self.blocks = AttributedParagraphBlocks(blocks)
            self.embeddedRanges = embeddedRanges
            self.underlineRanges = underlineRanges
            self.undecoratedRanges = undecoratedRanges
        }

        init(unmodified text: NSAttributedString, blocks: [AttributedParagraphBlock]) {
            self.text = text
            self.blocks = AttributedParagraphBlocks(blocks)
            shapedText = text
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

        private static let strikethroughKey = NSAttributedString.Key.strikethroughStyle.rawValue as NSString
        private static let underlineKey = NSAttributedString.Key.underlineStyle.rawValue as NSString

        private static func strikethroughAndUnderline(in text: NSAttributedString) -> (strikethrough: Bool, underline: Bool) {
            var strikethrough = false
            var underline = false
            let length = text.length
            var location = 0
            while location < length, !(strikethrough && underline) {
                var range = CFRange(location: 0, length: 0)
                let attributes = CFAttributedStringGetAttributes(text, location, &range) as NSDictionary
                if !strikethrough, attributes[strikethroughKey] != nil { strikethrough = true }
                if !underline, attributes[underlineKey] != nil { underline = true }
                location = max(location + 1, range.location + range.length)
            }
            return (strikethrough, underline)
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
