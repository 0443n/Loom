import AppKit
import CoreText
import XCTest
@testable import LoomCore
@testable import LoomUI

final class CoreTextBackendTests: XCTestCase {
    private let font = FontSpec(size: 13, weight: "regular")

    func testDocumentSpansKeepNativeDefaultsAndRunBoundaries() {
        typealias Label = LoomCoreTextBackend.Label
        var first = Label.Span("a", font: nil)
        first.identity = 1
        var second = first.replacingText("b")
        second.identity = 2
        var last = Label.Span("😎", font: .systemFont(ofSize: 16))
        last.underlineStyle = NSUnderlineStyle.double.rawValue
        last.strikeStyle = NSUnderlineStyle.thick.rawValue
        last.alignment = .right
        last.inkFromContext = true
        let label = Label(spans: [first, second, last], color: nil)
        XCTAssertNil(label.firstFont)
        XCTAssertNil(label.firstColor)
        XCTAssertEqual(CFArrayGetCount(CTLineGetGlyphRuns(label.line)), 3)
        let fields = label.bridged.attributes(at: 2, effectiveRange: nil)
        XCTAssertEqual(fields[.underlineStyle] as? Int, last.underlineStyle)
        XCTAssertEqual(fields[.strikethroughStyle] as? Int, last.strikeStyle)
        XCTAssertEqual((fields[.paragraphStyle] as? NSParagraphStyle)?.alignment, .right)
        XCTAssertEqual(fields[.init(kCTForegroundColorFromContextAttributeName as String)] as? Bool, true)
        XCTAssertEqual(CTTypesetterSuggestLineBreak(CTFramesetterGetTypesetter(label.framesetter), 0, 200), 4)
    }

    func testLabelFontAndColorRunsListPlainRunsAndRejectOtherAttributes() throws {
        let font = NSFont.systemFont(ofSize: 13)
        let bold = NSFont.boldSystemFont(ofSize: 13)
        let text = NSMutableAttributedString(string: "abc", attributes: [.font: font, .foregroundColor: NSColor.red])
        text.addAttribute(.font, value: bold, range: NSRange(location: 2, length: 1))
        let runs = try XCTUnwrap(LoomCoreTextBackend.Label(input: text).fontAndColorRuns)
        XCTAssertEqual(runs.map(\.font), [font, bold])
        XCTAssertEqual(runs.map(\.color), [.red, .red])
        XCTAssertEqual(LoomCoreTextBackend.Label.empty.fontAndColorRuns?.count, 0)
        XCTAssertNil(LoomCoreTextBackend.Label("x", font: font).fontAndColorRuns)
        text.addAttribute(.link, value: "https://telegram.org", range: NSRange(location: 0, length: 1))
        XCTAssertNil(LoomCoreTextBackend.Label(input: text).fontAndColorRuns)
    }

    func testLabelForegroundAtIndexReadsEachRunAndRejectsOutOfRange() {
        let text = NSMutableAttributedString(string: "ab", attributes: [.foregroundColor: NSColor.red])
        text.addAttribute(.foregroundColor, value: NSColor.blue, range: NSRange(location: 1, length: 1))
        let label = LoomCoreTextBackend.Label(input: text)
        XCTAssertEqual(label.foreground(at: 0), .red)
        XCTAssertEqual(label.foreground(at: 1), .blue)
        XCTAssertNil(label.foreground(at: 2))
        XCTAssertNil(label.foreground(at: -1))
        XCTAssertNil(LoomCoreTextBackend.Label("x", font: .systemFont(ofSize: 13)).foreground(at: 0))
    }

    func testLabelPreservesHostDecorations() throws {
        let label = LoomCoreTextBackend.Label("abc", font: .systemFont(ofSize: 13))
        let rect = CGRect(x: 1, y: 2, width: 8, height: 13)
        let range = NSRange(location: 0, length: 1)
        let host = try XCTUnwrap(label.hostLayout(lines: [label.line], origins: [.zero], size: label.size, lineHeight: 16,
                                                  paletteIdentity: 0, spoilers: [(range, rect)], spoilerColor: NSColor.gray.cgColor,
                                                  emojis: [(range, "123", rect)], lineFills: [[(rect, NSColor.red.cgColor)]]))
        XCTAssertEqual(host.lineFills.first?.first?.rect, rect)
        XCTAssertEqual(host.emojis.first?.id, "123")
        XCTAssertEqual(host.spoilers.first?.range, range)
    }

    func testDetachedMeasurementUsesContextStringsAndFonts() {
        var context = LoomUIContext(theme: .light, localize: { "translated " + $0 })
        context.format = { key, args in key + args[0].text }
        let environment = context.makeEnvironment()
        XCTAssertEqual(environment.localized("title"), "translated title")
        XCTAssertEqual(environment.formatted("name", [.string("Alice")]), "nameAlice")
        XCTAssertTrue(environment is LoomTextFontProvider)
        XCTAssertTrue(environment is LoomSpanTextLayout)
    }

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

    func testLineModesAndNativeStylesDoNotShareLayouts() throws {
        let backend = LoomCoreTextBackend()
        let native = NSFont.systemFont(ofSize: 13)
        var request = LoomTextRequest("First line\nSecond line with more text", font: font, maxWidth: 120, lineLimit: 1)
        let standard = try XCTUnwrap(backend.coreLayout(request, theme: .light))
        request.lineMode = .compact
        let compact = try XCTUnwrap(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .systemBlue))
        XCTAssertEqual(compact.host.lines.count, 1)
        XCTAssertTrue(compact.truncated)
        XCTAssertLessThanOrEqual(compact.lineGeometry[0].width, 120.5)
        XCTAssertTrue(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .systemBlue) === compact)
        XCTAssertFalse(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .red) === compact)
        XCTAssertFalse(backend.coreLayout(request, theme: .light, nativeFont: .boldSystemFont(ofSize: 13), nativeInk: .systemBlue) === compact)
        XCTAssertFalse(backend.coreLayout(request, theme: .light) === standard)
        request.lineMode = .textView
        let paragraph = try XCTUnwrap(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .systemBlue))
        XCTAssertFalse(paragraph === compact)
        var options = TextSystem.AttributedParagraphOptions()
        options.rules = .textView
        options.lineLimit = 1
        let reference = TextSystem.AttributedParagraph(try XCTUnwrap(compact.selectionText)).shape(width: 120, options: options)
        XCTAssertEqual(paragraph.size, reference.size)
        XCTAssertEqual(paragraph.host.origins, reference.glyphOrigins())
    }

    func testCompactKeepsFirstRunDirectionAndUnadjustedBaseline() throws {
        let backend = LoomCoreTextBackend()
        let native = try XCTUnwrap(NSFont(name: "Georgia", size: 14))
        for text in ["abc שלום", "שלום abc", "שלום", "a\tb  ", "🎨"] {
            var request = LoomTextRequest(text, font: font, maxWidth: 310)
            request.lineMode = .compact
            let layout = try XCTUnwrap(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .red))
            let height = floor(CTFontGetAscent(native) + CTFontGetDescent(native))
            let line = try XCTUnwrap(layout.host.lines.first)
            let first = try XCTUnwrap((CTLineGetGlyphRuns(line) as? [CTRun])?.first)
            let flush = CTRunGetStatus(first).contains(.rightToLeft) ? 1.0 : 0.0
            XCTAssertEqual(layout.host.origins.first?.x, CGFloat(CTLineGetPenOffsetForFlush(line, flush, layout.size.width)))
            XCTAssertEqual(layout.host.origins.first?.y, height - 2 * floor(height * 0.12))
            request.lineMode = .singleLine
            request.maxWidth = 2
            let narrow = try XCTUnwrap(backend.coreLayout(request, theme: .light))
            XCTAssertTrue(narrow.truncated)
            XCTAssertEqual(narrow.host.lines.count, 1)
        }
    }

    func testSingleLineFollowsTheBaselinePolicyOfPrepareSingleLine() throws {
        let backend = LoomCoreTextBackend()
        let native = try XCTUnwrap(NSFont(name: "Georgia", size: 14))
        for text in ["12:45", "Today", "שלום abc"] {
            let attributed = NSAttributedString(string: text, attributes: [.font: native, .foregroundColor: NSColor.red])
            let legacy = try XCTUnwrap(TextSystem.prepareSingleLine(attributed, maxWidth: 400, centered: false))
            var request = LoomTextRequest(text, font: font, maxWidth: 400, lineLimit: 1, alignment: .leading)
            request.lineMode = .singleLine
            let lifted = try XCTUnwrap(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .red))
            XCTAssertEqual(lifted.host.origins, legacy.origins)
            XCTAssertEqual(lifted.size, legacy.size)
            request.alignsToSystemBaseline = false
            let unlifted = try XCTUnwrap(backend.coreLayout(request, theme: .light, nativeFont: native, nativeInk: .red))
            let height = floor(CTFontGetAscent(native) + CTFontGetDescent(native))
            XCTAssertEqual(unlifted.host.origins.first?.y, height - 2 * floor(height * 0.12))
        }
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

    func testCanonicalEquivalencePreservesUTF16Positions() throws {
        let backend = LoomCoreTextBackend()
        let a = try XCTUnwrap(backend.coreLayout(LoomTextRequest("é", font: font), theme: .light))
        let b = try XCTUnwrap(backend.coreLayout(LoomTextRequest("e\u{301}", font: font), theme: .light))
        XCTAssertEqual(a.lineGeometry.first?.range.length, 1)
        XCTAssertEqual(b.lineGeometry.first?.range.length, 2)
        XCTAssertNil(a.offset(ofCharacter: -1))
        XCTAssertNil(a.offset(ofCharacter: 2))
        XCTAssertNotNil(b.offset(ofCharacter: 2))
    }

    func testBaselinePolicyParticipatesInCacheIdentity() throws {
        let backend = LoomCoreTextBackend()
        var request = LoomTextRequest("Body", font: FontSpec(size: 15))
        let aligned = try XCTUnwrap(backend.coreLayout(request, theme: .light))
        request.alignsToSystemBaseline = false
        let native = try XCTUnwrap(backend.coreLayout(request, theme: .light))
        XCTAssertFalse(aligned === native)
        XCTAssertEqual(native.lineGeometry.first?.origin.y, native.lineHeight - 2 * floor(native.lineHeight * 0.12))
    }

    func testWrappingBeforeTruncationPreservesLineLimitAndGlyphCount() throws {
        let backend = LoomCoreTextBackend()
        var request = LoomTextRequest("A", font: FontSpec(size: 13), maxWidth: 155, lineLimit: 2)
        request.wrapsBeforeTruncating = true
        let short = try XCTUnwrap(backend.coreLayout(request, theme: .light))
        XCTAssertEqual(short.lineGeometry.first?.glyphCount, 1)
        XCTAssertFalse(short.truncated)
        request.text = LoomParsedSpans(plain: String(repeating: "Read more about this story. ", count: 10))
        let long = try XCTUnwrap(backend.coreLayout(request, theme: .light))
        XCTAssertEqual(long.lineGeometry.count, 2)
        XCTAssertTrue(long.truncated)
        XCTAssertLessThanOrEqual(long.size.width, request.maxWidth)
        request.wrapsBeforeTruncating = false
        XCTAssertFalse(long === backend.coreLayout(request, theme: .light))
    }

    func testDisabledCacheRetainsNoLayouts() {
        let backend = LoomCoreTextBackend(layoutLimit: 0)
        XCTAssertNotNil(backend.coreLayout(LoomTextRequest("Hello", font: font), theme: .light))
        XCTAssertEqual(backend.cachedLayouts, 0)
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
        XCTAssertEqual(wrapped.offset(ofCharacter: second.range.location), second.origin)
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

    func testNativeFacesStyleRunsWithTheHostFontsAndInks() throws {
        let backend = LoomCoreTextBackend()
        let base = NSFont.systemFont(ofSize: 13)
        let faces = LoomCoreTextBackend.NativeFaces(bold: .boldSystemFont(ofSize: 13), italic: NSFont(name: "Georgia-Italic", size: 13)!,
                                                    boldItalic: NSFont(name: "Georgia-BoldItalic", size: 13)!, mono: .monospacedSystemFont(ofSize: 13, weight: .regular),
                                                    inks: ["link": .systemRed, "code": .systemGreen])
        var bold = LoomRun(location: 0, length: 4)
        bold.weight = "bold"
        var both = LoomRun(location: 5, length: 4)
        both.weight = "bold"
        both.italic = true
        both.underline = true
        var link = LoomRun(location: 10, length: 4)
        link.link = "l0"
        var code = LoomRun(location: 15, length: 4)
        code.mono = true
        code.color = .token("code")
        let spans = LoomParsedSpans(LoomRichText(string: "bold both link code", runs: [bold, both, link, code]))
        let request = LoomTextRequest(text: spans, font: font, maxWidth: 400)
        XCTAssertNil(backend.coreLayout(request, theme: .light, nativeFont: base, nativeInk: .black))
        let layout = try XCTUnwrap(backend.coreLayout(request, theme: .light, nativeFont: base, nativeInk: .black, nativeFaces: faces))
        let text = try XCTUnwrap(layout.selectionText)
        XCTAssertEqual(text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, faces.bold)
        XCTAssertEqual(text.attribute(.font, at: 5, effectiveRange: nil) as? NSFont, faces.boldItalic)
        XCTAssertNotNil(text.attribute(.underlineStyle, at: 5, effectiveRange: nil))
        var struck = LoomRun(location: 0, length: 4)
        struck.strike = true
        let strikes = LoomParsedSpans(LoomRichText(string: "bold", runs: [struck]))
        let native = try XCTUnwrap(backend.coreLayout(LoomTextRequest(text: strikes, font: font, maxWidth: 400), theme: .light, nativeFont: base, nativeInk: .black, nativeFaces: faces))
        XCTAssertNil(native.selectionText?.attribute(.strikethroughStyle, at: 0, effectiveRange: nil))
        let drawn = try XCTUnwrap(backend.coreLayout(LoomTextRequest(text: strikes, font: font, maxWidth: 400), theme: .light, nativeFont: base, nativeInk: .black))
        XCTAssertNotNil(drawn.selectionText?.attribute(.strikethroughStyle, at: 0, effectiveRange: nil))
        XCTAssertEqual((text.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor)?.cgColor, .systemRed)
        XCTAssertEqual(text.attribute(.font, at: 15, effectiveRange: nil) as? NSFont, faces.mono)
        XCTAssertEqual((text.attribute(.foregroundColor, at: 15, effectiveRange: nil) as? NSColor)?.cgColor, .systemGreen)
        XCTAssertEqual(text.attribute(.foregroundColor, at: 4, effectiveRange: nil) as? NSColor, .black)
        XCTAssertEqual(layout.host.links.map(\.target), ["l0"])
        let filled = layout.host.withFills([(CGRect(x: 0, y: 0, width: 4, height: 1), NSColor.black.cgColor)],
                                           backgroundFills: [(CGRect(x: 0, y: 2, width: 4, height: 1), NSColor.black.cgColor)])
        XCTAssertEqual(filled.fills.map(\.rect), [CGRect(x: 0, y: 0, width: 4, height: 1)])
        XCTAssertEqual(filled.backgroundFills.map(\.rect), [CGRect(x: 0, y: 2, width: 4, height: 1)])
        let title = NSFont.systemFont(ofSize: 15, weight: .medium)
        let named = LoomCoreTextBackend.NativeFaces(bold: faces.bold, italic: faces.italic, boldItalic: faces.boldItalic, mono: faces.mono, named: ["title": title])
        var titled = LoomRun(location: 0, length: 5)
        titled.fontName = "title"
        titled.weight = "bold"
        var unknown = LoomRun(location: 6, length: 4)
        unknown.fontName = "missing"
        unknown.weight = "bold"
        let mixed = LoomParsedSpans(LoomRichText(string: "Title body", runs: [titled, unknown]))
        let shaped = try XCTUnwrap(backend.coreLayout(LoomTextRequest(text: mixed, font: font, maxWidth: 400), theme: .light, nativeFont: base, nativeInk: .black, nativeFaces: named))
        XCTAssertEqual(shaped.selectionText?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, title)
        XCTAssertEqual(shaped.selectionText?.attribute(.font, at: 6, effectiveRange: nil) as? NSFont, faces.bold)
    }
}
