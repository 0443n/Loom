import AppKit
import CoreText
import XCTest
@testable import LoomCore
@testable import LoomUI

final class CoreTextBackendQuotesTests: XCTestCase {
    private let base = NSFont.systemFont(ofSize: 13)
    private let header = NSFont.systemFont(ofSize: 13, weight: .medium)
    private let mono = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    private var faces: LoomCoreTextBackend.NativeFaces {
        LoomCoreTextBackend.NativeFaces(bold: .boldSystemFont(ofSize: 13), italic: base, boldItalic: base, mono: mono,
                                        inks: ["quote": .systemBlue, "quote2": .systemRed, "pre": .systemGreen, "code": .systemOrange])
    }

    func testQuoteAndPreSpansShapeAsTheParagraphBlocksTheyDescribe() throws {
        let string = "intro\nquoted text that wraps over a few lines of the bubble\nlet x = 1\noutro"
        let text = string as NSString
        let quoteRange = text.range(of: "quoted text that wraps over a few lines of the bubble")
        let preRange = text.range(of: "let x = 1")
        var quote = LoomQuote(id: "q0", color: .token("quote"))
        quote.secondary = .token("quote2")
        quote.collapsible = true
        var pre = LoomQuote(id: "q1", color: .token("code"))
        pre.code = true
        pre.header = "swift"
        var quoted = LoomRun(location: quoteRange.location, length: 7)
        quoted.quote = quote
        var bold = LoomRun(location: quoteRange.location + 7, length: 4)
        bold.quote = quote
        bold.weight = "bold"
        var rest = LoomRun(location: quoteRange.location + 11, length: quoteRange.length - 11)
        rest.quote = quote
        var code = LoomRun(location: preRange.location, length: preRange.length)
        code.quote = pre
        code.mono = true
        code.color = .token("pre")
        let spans = LoomParsedSpans(LoomRichText(string: string, runs: [quoted, bold, rest, code]))
        let paragraph = try XCTUnwrap(LoomCoreTextBackend.quotedParagraph(spans, font: base, ink: .black, faces: faces, headerFont: header))

        XCTAssertEqual(paragraph.quotes.map(\.range), [quoteRange, preRange])
        XCTAssertEqual(paragraph.quotes.map(\.style.collapsible), [true, false])
        XCTAssertEqual(paragraph.quotes[0].main, .systemBlue)
        XCTAssertEqual(paragraph.quotes[0].secondary, .systemRed)
        XCTAssertNil(paragraph.quotes[0].header)
        XCTAssertEqual(paragraph.quotes[1].main, .systemOrange)
        XCTAssertEqual(paragraph.quotes[1].header?.label.string, "swift")
        XCTAssertEqual(paragraph.quotes[1].header?.label.firstFont, header)
        XCTAssertEqual(paragraph.quotes[1].header?.label.firstColor, .systemOrange)

        let shaped = paragraph.label.bridged
        XCTAssertEqual(shaped.string, string)
        XCTAssertEqual(shaped.attribute(.font, at: preRange.location, effectiveRange: nil) as? NSFont, mono)
        XCTAssertEqual((shaped.attribute(.foregroundColor, at: preRange.location, effectiveRange: nil) as? NSColor)?.cgColor, .systemGreen)
        XCTAssertEqual(shaped.attribute(.font, at: quoteRange.location + 7, effectiveRange: nil) as? NSFont, faces.bold)

        let reference = NSMutableAttributedString(string: string, attributes: [.font: base, .foregroundColor: NSColor.black])
        reference.addAttribute(.font, value: faces.bold, range: NSRange(location: quoteRange.location + 7, length: 4))
        reference.addAttributes([.font: mono, .foregroundColor: NSColor.systemGreen], range: preRange)
        let headerWidth = try XCTUnwrap(paragraph.quotes[1].header).size.width
        let blocks = [TextSystem.AttributedParagraphBlock(range: quoteRange, padding: 4, trailingInset: 20, id: 0),
                      TextSystem.AttributedParagraphBlock(range: preRange, padding: 4, trailingInset: 20, headerSize: CGSize(width: headerWidth, height: 20), id: 1)]
        var options = TextSystem.AttributedParagraphOptions()
        options.rules = .textView
        for width: CGFloat in [80, 200, 10_000] {
            let candidate = paragraph.paragraph.shape(width: width, options: options)
            let legacy = TextSystem.AttributedParagraph(LoomCoreTextBackend.Label(input: reference), blocks: blocks).shape(width: width, options: options)
            XCTAssertEqual(candidate.size, legacy.size, "\(width)")
            XCTAssertEqual(candidate.blocks.map(\.frame), legacy.blocks.map(\.frame), "\(width)")
            XCTAssertEqual(candidate.lines.map(\.range), legacy.lines.map(\.range), "\(width)")
            XCTAssertEqual(candidate.glyphOrigins(), legacy.glyphOrigins(), "\(width)")
            XCTAssertEqual(candidate.blocks.count, 2)
        }
    }

    func testStruckRunsDecorateTheQuotedParagraph() throws {
        var struck = LoomRun(location: 0, length: 4)
        struck.strike = true
        var quote = LoomQuote(id: "q", color: .token("quote"))
        quote.space = 4
        var quoted = LoomRun(location: 5, length: 5)
        quoted.quote = quote
        let spans = LoomParsedSpans(LoomRichText(string: "gone\nquote", runs: [struck, quoted]))
        let paragraph = try XCTUnwrap(LoomCoreTextBackend.quotedParagraph(spans, font: base, ink: .black, faces: faces, headerFont: header))
        XCTAssertNotNil(paragraph.label.bridged.attribute(.strikethroughStyle, at: 0, effectiveRange: nil))
        XCTAssertNil(paragraph.label.bridged.attribute(.strikethroughStyle, at: 5, effectiveRange: nil))
        var options = TextSystem.AttributedParagraphOptions()
        options.rules = .textView
        let shape = paragraph.paragraph.shape(width: 300, options: options)
        XCTAssertEqual(shape.decorations.map(\.kind), [.strikethrough])
        XCTAssertEqual(shape.blocks.count, 1)
    }
}
