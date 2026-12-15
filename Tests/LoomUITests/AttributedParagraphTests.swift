import AppKit
import CoreText
import XCTest
@testable import LoomUI

final class AttributedParagraphTests: XCTestCase {
    private typealias Block = TextSystem.AttributedParagraphBlock
    private typealias Options = TextSystem.AttributedParagraphOptions
    private typealias Paragraph = TextSystem.AttributedParagraph
    private typealias Shape = TextSystem.AttributedParagraphShape

    private func text(_ string: String, color: NSColor = .black) -> NSMutableAttributedString {
        NSMutableAttributedString(string: string, attributes: [.font: NSFont(name: "Helvetica", size: 13)!, .foregroundColor: color])
    }

    private func options(_ change: (inout Options) -> Void = { _ in }) -> Options {
        var options = Options()
        options.rules = .textView
        change(&options)
        return options
    }

    private func block(_ location: Int, _ length: Int, header: CGSize = .zero, id: Int = 0) -> Block {
        Block(range: NSRange(location: location, length: length), padding: 4, trailingInset: 20, headerSize: header, id: id)
    }

    private func tokenColor(_ line: CTLine, key: String) -> NSColor? {
        (CTLineGetGlyphRuns(line) as! [CTRun]).last.flatMap { (CTRunGetAttributes($0) as NSDictionary)[key] as? NSColor }
    }

    func testExistingEntryPointKeepsAdjacentQuotesOfStarsTransactions() {
        let content = text("Gift for you\nlet a = 1\nquoted words follow here\nThank you")
        let shape = TextSystem.shapeAttributedParagraph(content, width: 120, blocks: [
            block(13, 10, header: CGSize(width: 40, height: 20)), block(23, 25),
        ])
        XCTAssertEqual(shape.size, CGSize(width: 107, height: 101))
        XCTAssertEqual(shape.lines.map(\.range.length), [13, 10, 13, 12, 9])
        XCTAssertEqual(shape.lines.map(\.frame), [
            CGRect(x: 0, y: 11, width: 64, height: 13), CGRect(x: 8, y: 50, width: 47, height: 13), CGRect(x: 8, y: 64, width: 79, height: 13),
            CGRect(x: 8, y: 78, width: 63, height: 13), CGRect(x: 0, y: 98, width: 61, height: 13),
        ])
        XCTAssertEqual(shape.blocks.map(\.frame), [CGRect(x: 0, y: 17, width: 107, height: 69)])
        XCTAssertEqual(shape.blocks.map(\.firstLine), [NSRange(location: 13, length: 10)])
    }

    func testExistingEntryPointKeepsLimitedQuotesOfTranslate() {
        let content = text("Translate this quoted text that is far too long for two lines of it")
        let shape = TextSystem.shapeAttributedParagraph(content, width: 150, lineLimit: 2, blocks: [block(15, 11)])
        XCTAssertTrue(shape.truncated)
        XCTAssertEqual(shape.size, CGSize(width: 146, height: 28))
        XCTAssertEqual(shape.lines.map(\.range), [NSRange(location: 0, length: 27), NSRange(location: 27, length: 40)])
        XCTAssertEqual(shape.lines.map(\.frame), [CGRect(x: 0, y: 11, width: 146, height: 13), CGRect(x: 0, y: 25, width: 143, height: 13)])
        XCTAssertEqual(shape.blocks.map(\.frame), [CGRect(x: 0, y: -2, width: 174, height: 21)])
        XCTAssertNotNil(tokenColor(shape.lines[1].line, key: NSAttributedString.Key.foregroundColor.rawValue))
    }

    func testExistingEntryPointIgnoresInfiniteWidthAndQuotesOpenedByTheLastLine() {
        XCTAssertTrue(TextSystem.shapeAttributedParagraph(text("plain quote"), width: .infinity).lines.isEmpty)
        let shape = TextSystem.shapeAttributedParagraph(text("plain quote"), width: 150, blocks: [block(6, 5)])
        XCTAssertEqual(shape.size, CGSize(width: 64, height: 14))
        let matched = Paragraph(text("plain quote"), blocks: [block(6, 5)]).shape(width: 150, options: options())
        XCTAssertEqual(matched.size, CGSize(width: 64, height: 19))
    }

    func testAdjacentBlocksWithDifferentIdentifiersGetTheirOwnSpacingAndFrame() {
        let content = text("one\ntwo\nthree")
        func shape(_ ids: [Int]) -> Shape { Paragraph(content, blocks: [block(0, 4, id: ids[0]), block(4, 4, id: ids[1])]).shape(width: 200, options: options()) }
        let joined = shape([1, 1])
        let separate = shape([1, 2])
        XCTAssertEqual(joined.blocks.count, 1)
        XCTAssertEqual(separate.blocks.map(\.index), [0, 1])
        XCTAssertEqual(separate.lines[1].frame.minY - joined.lines[1].frame.minY, 11)
        XCTAssertEqual(Set(separate.blocks.map(\.frame.width)).count, 1)
        XCTAssertEqual(separate.lines.map(\.startsInBlock), [true, true, false])
    }

    func testLastLimitedLineHasNoBlock() {
        let content = text("quoted words that need more than a single line")
        let shape = Paragraph(content, blocks: [block(0, content.length)]).shape(width: 100, options: options { $0.lineLimit = 1 })
        XCTAssertTrue(shape.blocks.isEmpty)
        XCTAssertEqual(shape.lines[0].frame.minX, 8)
    }

    func testTrailingCutoutNarrowsLinesAndShiftsRightToLeftGlyphs() {
        let cutout = CGSize(width: 60, height: 30)
        let options = options { $0.cutouts = .init(topTrailing: cutout) }
        let latin = Paragraph(text("several words that wrap beside a small picture and continue under it at the full width")).shape(width: 160, options: options)
        XCTAssertEqual(latin.lines[0].frame.minX, 0)
        XCTAssertLessThanOrEqual(latin.lines[0].frame.width, 100)
        XCTAssertGreaterThan(latin.lines[2].frame.width, 100)
        let hebrew = Paragraph(text("שלום")).shape(width: 160, options: options)
        let pen = CGFloat(CTLineGetPenOffsetForFlush(hebrew.lines[0].line, 1, Double(hebrew.size.width)))
        XCTAssertEqual(hebrew.glyphOrigins()[0].x, pen - cutout.width)
    }

    func testTruncationTypesTokenAndColor() {
        let content = text("beginning of a sentence and its ending", color: .red)
        func line(_ change: (inout Options) -> Void) -> Shape.Line {
            Paragraph(content).shape(width: 90, options: options { $0.lineLimit = 1; change(&$0) }).lines[0]
        }
        let key = kCTForegroundColorAttributeName as String
        XCTAssertEqual(tokenColor(line { _ in }.line, key: key), .red)
        XCTAssertEqual(tokenColor(line { $0.truncationColor = .green }.line, key: key), .green)
        let start = line { $0.truncation = .start }
        XCTAssertEqual(CTLineGetStringIndexForPosition(start.line, CGPoint(x: start.frame.width - 1, y: 0)), content.length)
        let token = line { $0.truncationToken = self.text(" more", color: .blue) }
        XCTAssertLessThanOrEqual(token.frame.width, 90)
        XCTAssertEqual((CTLineGetGlyphRuns(token.line) as! [CTRun]).last.map(CTRunGetGlyphCount), 5)
    }

    func testExactWidthTakesTheTruncationPath() {
        let content = text("exact")
        let line = CTLineCreateWithAttributedString(content)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        XCTAssertTrue(Paragraph(content).shape(width: width, options: options { $0.lineLimit = 1 }).truncated)
        XCTAssertFalse(Paragraph(content).shape(width: width.nextUp, options: options { $0.lineLimit = 1 }).truncated)
    }

    func testDirectionUsesTheFirstRunExceptOnTheLastAllowedLine() {
        let content = text("abc שלום")
        XCTAssertEqual(Paragraph(content).shape(width: 200, options: options()).lines[0].flush, 0)
        XCTAssertEqual(Paragraph(content).shape(width: 200, options: options { $0.lineLimit = 1 }).lines[0].flush, 1)
        XCTAssertEqual(Paragraph(text("שלום")).shape(width: 200, options: options { $0.penFlush = 1 }).lines[0].flush, 0)
        XCTAssertEqual(Paragraph(text("שלום")).shape(width: 200, options: options { $0.penFlush = 0.5 }).lines[0].flush, 0.5)
    }

    func testRightToLeftGlyphsInABlockMoveBeforeTheTrailingInset() {
        let shape = Paragraph(text("שלום"), blocks: [block(0, 4)]).shape(width: 200, options: options())
        let pen = CGFloat(CTLineGetPenOffsetForFlush(shape.lines[0].line, 1, Double(shape.size.width)))
        XCTAssertEqual(shape.glyphOrigins()[0].x, pen + 8 - 28)
    }

    func testBaselineOffsetLineSpacingAndDrawingSize() {
        let shape = Paragraph(text("one\ntwo")).shape(width: 200, options: options {
            $0.lineSpacing = 3.5
            $0.baselineOffset = 2
            $0.glyphOffset = -4
        })
        XCTAssertEqual(shape.lines.map(\.frame.minY), [8, 24.5])
        XCTAssertEqual(shape.size.height, 33)
        XCTAssertEqual(shape.glyphOrigins(drawingSize: CGSize(width: shape.size.width, height: 43)).map(\.y), [9, 25.5])
    }

    func testDecorationsFollowAttributeRunsAndHostRanges() {
        let content = text("plain struck under ZZ")
        content.addAttribute(.strikethroughStyle, value: 1, range: NSRange(location: 6, length: 6))
        let embedded = NSRange(location: 19, length: 2)
        func paragraph(undecorated: [NSRange] = []) -> Paragraph {
            Paragraph(content, embeddedRanges: [embedded], underlineRanges: [NSRange(location: 6, length: 6)], undecoratedRanges: undecorated)
        }
        let shape = paragraph().shape(width: 400, options: options())
        XCTAssertEqual(shape.decorations.map(\.kind), [.strikethrough, .underline])
        XCTAssertEqual(shape.decorations[0].frame.height, CTFontGetCapHeight(NSFont(name: "Helvetica", size: 13)!))
        XCTAssertEqual(shape.decorations[0].frame.minX, shape.decorations[1].frame.minX)
        let start = CTLineGetOffsetForStringIndex(shape.lines[0].line, embedded.location, nil)
        XCTAssertEqual(shape.embeddedItems.map(\.range), [embedded])
        XCTAssertEqual(shape.embeddedItems[0].rect.minX, floor(start) - 1)
        XCTAssertEqual(shape.embeddedItems[0].rect.width.truncatingRemainder(dividingBy: 2), 0)
        XCTAssertTrue(paragraph(undecorated: [NSRange(location: 6, length: 6)]).shape(width: 400, options: options()).decorations.isEmpty)
        XCTAssertEqual(TextSystem.shapeAttributedParagraph(content, width: 400).decorations.count, 0)
    }

    func testRangeRectsCoverEachLine() {
        let shape = Paragraph(text("first words\nsecond words")).shape(width: 200, options: options())
        let rects = shape.textRects(for: NSRange(location: 6, length: 12))
        XCTAssertEqual(rects.map(\.line), [0, 1])
        XCTAssertEqual(rects[1].rect.minX, 0)
        XCTAssertEqual(rects[1].rect.minY, shape.lines[1].frame.minY - 13 + 2)
        XCTAssertEqual(shape.coverRects(for: NSRange(location: 6, length: 12)).map(\.rect), rects.map(\.rect))
    }

    func testPreparedParagraphMatchesFreshShapingAcrossWidthsAndQueues() {
        let content = text("one two three four five שלום six seven\neight nine ten eleven twelve thirteen fourteen")
        content.addAttribute(.strikethroughStyle, value: 1, range: NSRange(location: 4, length: 30))
        func summary(_ shape: Shape) -> [CGRect] { [CGRect(origin: .zero, size: shape.size)] + shape.lines.map(\.frame) + shape.decorations.map(\.frame) }
        let widths: [CGFloat] = [300, 120, 77, 40, 300]
        let expected = widths.map { summary(Paragraph(content).shape(width: $0, options: options())) }
        let prepared = Paragraph(content)
        for (width, frames) in zip(widths, expected) {
            DispatchQueue(label: "paragraph").sync { XCTAssertEqual(summary(prepared.shape(width: width, options: options())), frames) }
        }
        let source = content.copy() as! NSAttributedString
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            XCTAssertEqual(widths.map { summary(Paragraph(source).shape(width: $0, options: options())) }, expected)
        }
    }

    func testTextWithoutVisibleGlyphsStillHasALayout() throws {
        for string in ["\u{3164}", "\u{200B}", "\u{200B}\u{200B}"] {
            let content = text(string)
            let shape = Paragraph(content).shape(width: 200, options: options())
            XCTAssertEqual(shape.lines.count, 1)
            XCTAssertEqual(shape.size, CGSize(width: 0, height: 14))
            XCTAssertEqual(shape.coverRects(for: NSRange(location: 0, length: content.length)).count, 1)
            let host = try XCTUnwrap(LoomHostTextLayout(lines: shape.lines.map(\.line), origins: shape.glyphOrigins(), size: shape.size,
                                                        lineHeight: shape.lineHeight, string: content, paletteIdentity: 0, supported: true))
            XCTAssertEqual(host.lines.count, 1)
        }
    }

    func testEmptyTextHasNoLines() {
        XCTAssertTrue(Paragraph(text("")).shape(width: 200, options: options()).lines.isEmpty)
        XCTAssertEqual(Paragraph(text("")).shape(width: 200, options: options { $0.fillsWidth = true }).size, CGSize(width: 200, height: 0))
    }
}
