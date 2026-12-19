import AppKit
import CoreText
import XCTest
@testable import LoomCore
@testable import LoomUI

final class CoreTextBackendTests: XCTestCase {
    private let font = FontSpec(size: 13, weight: "regular")

    private func attributedShape(_ text: String, width: CGFloat, alignment: LoomTextAlignment = .natural, lineLimit: Int? = nil) -> LoomHostTextLayout? {
        let string = NSAttributedString(string: text, attributes: [.font: LoomTextMetrics.font(font)])
        return TextSystem.shapeAttributedText(string, maxWidth: width, alignment: alignment, lineLimit: lineLimit)
    }

    private func assertSameGeometry(_ a: LoomHostTextLayout?, _ b: LoomHostTextLayout?, file: StaticString = #filePath, line: UInt = #line) {
        guard let a, let b else { return XCTFail("missing layout", file: file, line: line) }
        XCTAssertEqual(a.size, b.size, file: file, line: line)
        XCTAssertEqual(a.lineHeight, b.lineHeight, file: file, line: line)
        XCTAssertEqual(a.origins, b.origins, file: file, line: line)
        XCTAssertEqual(a.lines.map { CTLineGetStringRange($0).location }, b.lines.map { CTLineGetStringRange($0).location }, file: file, line: line)
        XCTAssertEqual(a.lines.map { CTLineGetGlyphCount($0) }, b.lines.map { CTLineGetGlyphCount($0) }, file: file, line: line)
        XCTAssertEqual(a.string, b.string, file: file, line: line)
    }

    func testPlainSpansLayOutAsTheAttributedStringTheyReplace() {
        let backend = LoomCoreTextBackend()
        for text in ["Hello", "A longer caption that wraps across several lines of the row", "כותרת ארוכה מאוד שנשברת לשורות", "🤡 General 東京 News   "] {
            for width: CGFloat in [40, 120, 400] {
                for limit in [0, 1, 2] {
                    for alignment in [LoomTextAlignment.natural, .center, .trailing, .naturalTrailing] {
                        let request = LoomTextRequest(text, font: font, maxWidth: width, lineLimit: limit, alignment: alignment)
                        let layout = backend.coreLayout(request, theme: .light)
                        assertSameGeometry(layout?.host, attributedShape(text, width: width, alignment: alignment, lineLimit: limit == 0 ? nil : limit))
                    }
                }
            }
        }
    }

    func testRichSpansKeepFontsLinksAndEmojiPlacement() throws {
        var bold = LoomRun(location: 0, length: 4)
        bold.weight = "semibold"
        var link = LoomRun(location: 5, length: 4)
        link.link = "https://telegram.org"
        var emoji = LoomRun(location: 10, length: 2)
        emoji.emoji = "5368324170671202286"
        let rich = LoomRichText(string: "Bold link 🙂 tail", runs: [bold, LoomRun(location: 4, length: 1), link, LoomRun(location: 9, length: 1), emoji, LoomRun(location: 12, length: 5)])
        let backend = LoomCoreTextBackend()
        let layout = try XCTUnwrap(backend.coreLayout(LoomTextRequest(rich, font: font, maxWidth: 300), theme: .light))
        let attributed = try XCTUnwrap(LoomSpanShaper.attributed(rich, font: font, color: nil, theme: .light, resolvesInk: true))
        let expected = TextSystem.shapeAttributedText(attributed.text, maxWidth: 300, alignment: .natural)
        assertSameGeometry(layout.host, expected)
        XCTAssertEqual(layout.host.links.map(\.target), ["https://telegram.org"])
        XCTAssertEqual(layout.host.links.map(\.range), [NSRange(location: 5, length: 4)])
        XCTAssertEqual(layout.host.emojis.map(\.id), ["5368324170671202286"])
        XCTAssertEqual(layout.host.emojis.first?.rect, expected?.embeddedRect(for: NSRange(location: 10, length: 2)))
        let runFonts = (CTLineGetGlyphRuns(layout.host.lines[0]) as! [CTRun]).compactMap { (CTRunGetAttributes($0) as NSDictionary)[NSAttributedString.Key.font] as? NSFont }
        XCTAssertTrue(runFonts.contains { $0.fontDescriptor.symbolicTraits.contains(.bold) })
    }

    func testEqualSpansShareOneCachedLayout() {
        let backend = LoomCoreTextBackend()
        var run = LoomRun(location: 0, length: 5)
        run.italic = true
        let first = backend.coreLayout(LoomTextRequest(LoomRichText(string: "Hello world", runs: [run, LoomRun(location: 5, length: 6)]), font: font, maxWidth: 200), theme: .light)
        let second = backend.coreLayout(LoomTextRequest(LoomRichText(string: "Hello world", runs: [run, LoomRun(location: 5, length: 6)]), font: font, maxWidth: 200), theme: .light)
        XCTAssertNotNil(first)
        XCTAssertTrue(first === second)
        XCTAssertEqual(backend.shapedCount, 1)
        let narrower = backend.coreLayout(LoomTextRequest(LoomRichText(string: "Hello world", runs: [run, LoomRun(location: 5, length: 6)]), font: font, maxWidth: 30), theme: .light)
        XCTAssertFalse(first === narrower)
        let night = backend.coreLayout(LoomTextRequest("Hello world", font: font, maxWidth: 200), theme: .dark)
        let day = backend.coreLayout(LoomTextRequest("Hello world", font: font, maxWidth: 200), theme: .light)
        XCTAssertFalse(night === day)
        XCTAssertEqual(backend.shapedCount, 4)
    }

    func testCacheStaysBounded() {
        let backend = LoomCoreTextBackend(layoutLimit: 4, costLimit: .max, widthLimit: 4)
        for index in 0 ..< 40 {
            XCTAssertNotNil(backend.coreLayout(LoomTextRequest("Row \(index)", font: font, maxWidth: 200), theme: .light))
            _ = backend.width("Row \(index)", font: font, trailingWhitespace: true, palette: LoomTheme.light)
        }
        XCTAssertLessThanOrEqual(backend.cachedLayouts, 8)
        XCTAssertNotNil(backend.coreLayout(LoomTextRequest("Row 39", font: font, maxWidth: 200), theme: .light))
        XCTAssertEqual(backend.shapedCount, 40)
        let small = LoomCoreTextBackend(layoutLimit: 1000, costLimit: 1, widthLimit: 4)
        for index in 0 ..< 10 { _ = small.coreLayout(LoomTextRequest("Row \(index)", font: font, maxWidth: 200), theme: .light) }
        XCTAssertLessThanOrEqual(small.cachedLayouts, 2)
    }

    func testTruncationGeometryAndHitTesting() throws {
        let backend = LoomCoreTextBackend()
        let text = "A caption that is much too long for its row"
        let layout = try XCTUnwrap(backend.coreLayout(LoomTextRequest(text, font: font, maxWidth: 80, lineLimit: 1), theme: .light))
        XCTAssertTrue(layout.truncated)
        XCTAssertEqual(layout.lineGeometry.count, 1)
        XCTAssertLessThanOrEqual(layout.lineGeometry[0].width, 80)
        XCTAssertFalse(layout.lineGeometry[0].rightToLeft)
        XCTAssertEqual(layout.characterIndex(at: CGPoint(x: -5, y: 0)), 0)
        XCTAssertEqual(layout.offset(ofCharacter: 0)?.x, layout.lineGeometry[0].origin.x)

        let wrapped = try XCTUnwrap(backend.coreLayout(LoomTextRequest(text, font: font, maxWidth: 80), theme: .light))
        XCTAssertFalse(wrapped.truncated)
        XCTAssertGreaterThan(wrapped.lineGeometry.count, 2)
        let second = wrapped.lineGeometry[1]
        XCTAssertEqual(wrapped.characterIndex(at: CGPoint(x: 0, y: second.origin.y)), second.range.location)
        XCTAssertEqual(wrapped.lineGeometry.map(\.range.length).reduce(0, +), (text as NSString).length)

        let rtl = try XCTUnwrap(backend.coreLayout(LoomTextRequest("כותרת", font: font, maxWidth: 200), theme: .light))
        XCTAssertTrue(rtl.lineGeometry[0].rightToLeft)
    }

    func testDrawingPaintsTheLines() throws {
        let layout = try XCTUnwrap(LoomCoreTextBackend().coreLayout(LoomTextRequest("Ink", font: font, color: .rgba(0x000000ff), maxWidth: 100), theme: .light))
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        layout.draw(in: context, at: CGPoint(x: 0, y: 4))
        let image = try XCTUnwrap(context.makeImage())
        let pixels = try XCTUnwrap(image.dataProvider?.data) as Data
        XCTAssertTrue(pixels.contains { $0 != 0 })
    }

    func testHostSizeAndWidthMatchCoreText() {
        for text in ["Badge", "12 345", "Night mode  "] {
            let attributed = NSAttributedString(string: text, attributes: [.font: LoomTextMetrics.font(font)])
            let line = CTLineCreateWithAttributedString(attributed)
            XCTAssertEqual(LoomTextMetrics.width(text, font: font), CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            XCTAssertEqual(LoomTextMetrics.width(text, font: font, trailingWhitespace: false),
                           CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)))
            XCTAssertEqual(LoomTextMetrics.hostSize(text, font: font, maxWidth: 60, lineLimit: 2),
                           TextSystem.shapeAttributedText(attributed, maxWidth: 60, alignment: .natural, lineLimit: 2)?.size)
        }
    }
}
