import AppKit
import LoomCore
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
        public var defaultFont: LoomFont?
        public var cutouts = Cutouts()
        public var truncation = CTLineTruncationType.end
        public var truncationColor: CGColor?
        public var penFlush: CGFloat = 0
        public var baselineOffset: CGFloat = 0
        public var glyphOffset: CGFloat = 0
        public var rightToLeftBlockInset: CGFloat = 28
        public var fillsWidth = false
        public var embeddedPixelScale: CGFloat?

        public init() {}
    }

    public struct AttributedParagraph {
        public let label: LoomCoreTextBackend.Label
        let shaped: LoomCoreTextBackend.Label
        let blocks: AttributedParagraphBlocks
        let embeddedRanges: [NSRange]
        let underlineRanges: [NSRange]
        let undecoratedRanges: [NSRange]
        let hasDecorations: Bool

        public init(_ source: LoomCoreTextBackend.Label, blocks: [AttributedParagraphBlock] = [], embeddedRanges: [NSRange] = [],
                    underlineRanges: [NSRange] = [], undecoratedRanges: [NSRange] = []) {
            let label = source.hidingGlyphs(in: embeddedRanges)
            let (hasStrikethrough, hasUnderline) = label.decorationFlags
            shaped = hasStrikethrough ? label.removingStrikethrough() : label
            hasDecorations = hasStrikethrough || !embeddedRanges.isEmpty || !underlineRanges.isEmpty || hasUnderline
            self.label = label
            self.blocks = AttributedParagraphBlocks(blocks)
            self.embeddedRanges = embeddedRanges
            self.underlineRanges = underlineRanges
            self.undecoratedRanges = undecoratedRanges
        }

        init(unmodified label: LoomCoreTextBackend.Label, blocks: [AttributedParagraphBlock]) {
            self.label = label
            self.blocks = AttributedParagraphBlocks(blocks)
            shaped = label
            embeddedRanges = []
            underlineRanges = []
            undecoratedRanges = []
            hasDecorations = false
        }

        public func shape(width: CGFloat, options: AttributedParagraphOptions = .init()) -> AttributedParagraphShape {
            guard label.length > 0, width.isFinite || options.rules == .textView,
                  let font = label.firstFont ?? options.defaultFont else {
                var empty = AttributedParagraphShape(options: options)
                if options.fillsWidth { empty.size.width = max(0, width) }
                return empty
            }
            var shaper = AttributedParagraphShaper(paragraph: self, width: width, font: font, options: options)
            return shaper.shape()
        }
    }
}
