import AppKit
import CoreText

struct AttributedParagraphDecorations {
    typealias Shape = TextSystem.AttributedParagraphShape

    private var embedded: [Shape.EmbeddedItem] = []
    private(set) var items: [Shape.Decoration] = []

    mutating func append(_ line: Shape.Line, at index: Int, start: Int, isTruncated: Bool,
                         paragraph: TextSystem.AttributedParagraph, font: NSFont) {
        if isTruncated, Self.takesColorFromContext(line.line, before: start) { return }
        paragraph.text.enumerateAttributes(in: line.range, options: []) { attributes, range, _ in
            let isEmbedded = appendEmbeddedItems(paragraph.embeddedRanges, in: range, line: line.line, at: index)
            let isDecorated = line.isLastAllowedLine || !Self.contains(range.location, in: paragraph.undecoratedRanges)
            guard isDecorated else { return }
            if !isEmbedded, attributes[.strikethroughStyle] != nil {
                let capHeight = CTFontGetCapHeight(attributes[.font] as? NSFont ?? font)
                appendRule(.strikethrough, range: range, height: capHeight, attributes: attributes, line: line, at: index)
            }
            if attributes[.underlineStyle] != nil || Self.contains(range.location, in: paragraph.underlineRanges) {
                appendRule(.underline, range: range, height: line.frame.height, attributes: attributes, line: line, at: index)
            }
        }
    }

    func placedEmbeddedItems(in shape: Shape) -> [Shape.EmbeddedItem] {
        embedded.map { item in
            let line = shape.lines[item.line]
            let pen = floor(CGFloat(CTLineGetPenOffsetForFlush(line.line, line.flush, Double(shape.size.width))))
            let rect = item.rect.offsetBy(dx: line.frame.minX, dy: line.frame.minY).offsetBy(dx: pen, dy: 0)
            return .init(index: item.index, line: item.line, range: item.range, rect: Self.floored(rect, to: shape.options.embeddedPixelScale))
        }
    }

    private mutating func appendRule(_ kind: Shape.Decoration.Kind, range: NSRange, height: CGFloat,
                                     attributes: [NSAttributedString.Key: Any], line: Shape.Line, at index: Int) {
        let lower = floor(CTLineGetOffsetForStringIndex(line.line, range.location, nil))
        var upper = ceil(CTLineGetOffsetForStringIndex(line.line, NSMaxRange(range), nil))
        if line.isLastAllowedLine {
            if lower > 0, upper == 0 { upper = line.frame.width }
            let visibleIndex = CTLineGetStringIndexForPosition(line.line, CGPoint(x: lower, y: line.frame.minY))
            if lower == 0, !NSLocationInRange(visibleIndex, range) { return }
        }
        let frame = CGRect(x: lower < upper ? lower : upper, y: 0, width: abs(upper - lower), height: height)
        items.append(.init(kind: kind, line: index, range: range, color: attributes[.foregroundColor] as? NSColor, frame: frame))
    }

    private mutating func appendEmbeddedItems(_ ranges: [NSRange], in range: NSRange, line: CTLine, at lineIndex: Int) -> Bool {
        var index = Self.firstIndex(endingAfter: range.location, in: ranges)
        var found = false
        while index < ranges.count, ranges[index].location < NSMaxRange(range) {
            let part = NSIntersectionRange(ranges[index], range)
            if let rect = Self.embeddedRect(for: part, in: line) {
                embedded.append(.init(index: index, line: lineIndex, range: part, rect: rect))
            }
            found = true
            index += 1
        }
        return found
    }

    private static func embeddedRect(for range: NSRange, in line: CTLine) -> CGRect? {
        let lineRange = CTLineGetStringRange(line)
        var secondaryStart: CGFloat = 0
        var secondaryEnd: CGFloat = 0
        let start = CTLineGetOffsetForStringIndex(line, range.location, &secondaryStart)
        _ = CTLineGetOffsetForStringIndex(line, NSMaxRange(range), &secondaryEnd)
        guard range.location >= lineRange.location, NSMaxRange(range) <= lineRange.location + lineRange.length,
              lineRange.location == range.location || start != 0 else { return nil }

        let extent = glyphExtent(of: range, in: line)
        let left = floor(extent?.minX ?? secondaryStart)
        let right = ceil(extent?.maxX ?? secondaryEnd)
        guard abs(right - left) < 200 else { return nil }
        var width = floor(abs(right - left))
        if Int(width) % 2 != 0 { width += 1 }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let rect = CGRect(x: min(left, right) + 1, y: floor(descent - (ascent + descent)), width: width, height: ceil(ascent + descent))
        return rect.insetBy(dx: -2, dy: -2)
    }

    private static func glyphExtent(of range: NSRange, in line: CTLine) -> (minX: CGFloat, maxX: CGFloat)? {
        var extent: (minX: CGFloat, maxX: CGFloat)?
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let runRange = CTRunGetStringRange(run)
            let count = CTRunGetGlyphCount(run)
            guard count > 0, runRange.location < NSMaxRange(range), runRange.location + runRange.length > range.location else { continue }
            let glyphs = CFRange(location: 0, length: count)
            var indices = [CFIndex](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            CTRunGetStringIndices(run, glyphs, &indices)
            CTRunGetPositions(run, glyphs, &positions)
            CTRunGetAdvances(run, glyphs, &advances)
            for glyph in 0 ..< count where NSLocationInRange(indices[glyph], range) {
                let left = positions[glyph].x
                let right = left + advances[glyph].width
                extent = (min(extent?.minX ?? left, left), max(extent?.maxX ?? right, right))
            }
        }
        return extent
    }

    private static func takesColorFromContext(_ line: CTLine, before start: Int) -> Bool {
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard attributes.object(forKey: kCTForegroundColorFromContextAttributeName) != nil else { continue }
            return CTRunGetStringRange(run).location <= start
        }
        return false
    }

    private static func floored(_ rect: CGRect, to scale: CGFloat?) -> CGRect {
        guard let scale else { return rect }
        return CGRect(x: floor(rect.minX * scale) / scale, y: floor(rect.minY * scale) / scale,
                      width: floor(rect.width * scale) / scale, height: floor(rect.height * scale) / scale)
    }

    private static func contains(_ location: Int, in ranges: [NSRange]) -> Bool {
        let index = firstIndex(endingAfter: location, in: ranges)
        return index < ranges.count && NSLocationInRange(location, ranges[index])
    }

    private static func firstIndex(endingAfter location: Int, in ranges: [NSRange]) -> Int {
        var low = 0
        var high = ranges.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(ranges[middle]) <= location { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
