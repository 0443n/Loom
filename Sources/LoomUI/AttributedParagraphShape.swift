import AppKit
import CoreText

extension TextSystem {
    public struct AttributedParagraphBlock {
        public let id: Int
        public let range: NSRange
        public let padding: CGFloat
        public let trailingInset: CGFloat
        public let headerSize: CGSize

        public init(range: NSRange, padding: CGFloat, trailingInset: CGFloat, headerSize: CGSize = .zero, id: Int = 0) {
            self.id = id
            self.range = range
            self.padding = padding
            self.trailingInset = trailingInset
            self.headerSize = headerSize
        }
    }

    public struct AttributedParagraphShape {
        public struct Line {
            public let line: CTLine
            public let range: NSRange
            public let frame: CGRect
            public let flush: CGFloat
            public let isLastAllowedLine: Bool
            public let isRightToLeft: Bool
            public let startsInBlock: Bool
        }
        public struct Block {
            public let index: Int
            public let firstLine: NSRange
            public var frame: CGRect
        }
        public struct EmbeddedItem {
            public let index: Int
            public let line: Int
            public let range: NSRange
            public let rect: CGRect
        }
        public struct Decoration {
            public enum Kind {
                case strikethrough
                case underline
            }

            public let kind: Kind
            public let line: Int
            public let range: NSRange
            public let color: NSColor?
            public let frame: CGRect
        }

        public internal(set) var lines: [Line] = []
        public internal(set) var blocks: [Block] = []
        public internal(set) var size = CGSize.zero
        public internal(set) var lineHeight: CGFloat = 0
        public internal(set) var truncated = false
        public internal(set) var embeddedItems: [EmbeddedItem] = []
        public internal(set) var decorations: [Decoration] = []
        let options: AttributedParagraphOptions

        init(options: AttributedParagraphOptions) {
            self.options = options
        }
    }

    public static func shapeAttributedParagraph(_ text: NSAttributedString, width: CGFloat, lineLimit: Int? = nil,
                                                truncationReserve: CGFloat = 0, blocks: [AttributedParagraphBlock] = [],
                                                defaultFont: NSFont? = nil) -> AttributedParagraphShape {
        shapeAttributedParagraph(text, width: width, lineLimit: lineLimit, truncationReserve: truncationReserve,
                                 blocks: blocks, defaultFont: defaultFont, topLeadingCutout: nil)
    }

    public static func shapeAttributedParagraph(_ text: NSAttributedString, width: CGFloat, lineLimit: Int? = nil,
                                                truncationReserve: CGFloat = 0, blocks: [AttributedParagraphBlock] = [],
                                                defaultFont: NSFont? = nil, topLeadingCutout: CGSize?) -> AttributedParagraphShape {
        var options = AttributedParagraphOptions()
        options.lineLimit = lineLimit
        options.defaultFont = defaultFont
        options.cutouts = .init(topLeading: topLeadingCutout, bottomTrailing: CGSize(width: truncationReserve, height: 0))
        return AttributedParagraph(unmodified: text, blocks: blocks).shape(width: width, options: options)
    }
}

extension TextSystem.AttributedParagraphShape {
    public func glyphOrigins(drawingSize: CGSize? = nil) -> [CGPoint] {
        let drawing = drawingSize ?? size
        let centeredX = round((drawing.width - size.width) / 2)
        let top = round((drawing.height - size.height) / 2)
        return lines.map { line in
            var pen = CGFloat(CTLineGetPenOffsetForFlush(line.line, line.flush, Double(drawing.width)))
            if options.penFlush == 0.5, line.flush != 0.5 { pen = centeredX }
            if line.flush == 1, let cutout = options.cutouts.topTrailing, line.frame.maxY <= cutout.height { pen -= cutout.width }
            if line.isRightToLeft, blocks.contains(where: { $0.frame.contains(line.frame.origin) }) { pen -= options.rightToLeftBlockInset }
            return CGPoint(x: pen + line.frame.minX, y: top + line.frame.minY + options.glyphOffset)
        }
    }

    public func textRects(for range: NSRange) -> [(line: Int, rect: CGRect)] {
        rects(for: range) { line, part in
            var secondaryStart: CGFloat = 0
            var secondaryEnd: CGFloat = 0
            let start = CTLineGetOffsetForStringIndex(line.line, part.location, &secondaryStart)
            let end = CTLineGetOffsetForStringIndex(line.line, NSMaxRange(part), &secondaryEnd)
            guard start == end else { return (min(start, end), abs(end - start)) }
            let left = min(start, secondaryStart, secondaryEnd)
            return (left, max(start, secondaryStart, secondaryEnd) - left)
        }
    }

    public func coverRects(for range: NSRange) -> [(line: Int, rect: CGRect)] {
        rects(for: range) { line, part in
            let start = CTLineGetOffsetForStringIndex(line.line, part.location, nil)
            let end = CTLineGetOffsetForStringIndex(line.line, NSMaxRange(part), nil)
            return (min(start, end), abs(end - start))
        } shift: { line in
            line.isRightToLeft ? size.width - line.frame.width : 0
        }
    }

    private func rects(for range: NSRange, extent: (Line, NSRange) -> (x: CGFloat, width: CGFloat),
                       shift: (Line) -> CGFloat = { _ in 0 }) -> [(line: Int, rect: CGRect)] {
        var result: [(line: Int, rect: CGRect)] = []
        for (index, line) in lines.enumerated() {
            let part = NSIntersectionRange(range, line.range)
            guard part.length > 0 else { continue }
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            _ = CTLineGetTypographicBounds(line.line, nil, &descent, &leading)
            let (x, width) = extent(line, part)
            let rect = CGRect(x: x + line.frame.minX + shift(line), y: line.frame.minY - line.frame.height + 2,
                              width: width, height: line.frame.height + ceil(descent - leading))
            result.append((index, rect))
        }
        return result
    }
}
