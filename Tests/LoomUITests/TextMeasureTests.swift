import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class TextMeasureTests: XCTestCase {
    static let samples = ["Sample Contact", "", "Anna-Maria Kowalski-Brandt von Hohenberg und Weißenfels", "王小明 测试 通话", "محمد عبد الله", "👨‍👩‍👧‍👦 Family 🇺🇸", "office ffi fl", "Line one\nLine two"]
    static let fonts: [(Value, CGFloat, Int?)] = [
        (.record(["size": .int(26), "weight": .string("medium")]), 300, nil),
        (.record(["size": .int(13), "weight": .string("medium")]), .greatestFiniteMagnitude, nil),
        (.record(["size": .int(12), "design": .string("rounded")]), 100, 1),
        (.int(13), 120, 2),
    ]

    func testMeasureEqualsShapeAttributedText() {
        for (fontValue, width, limit) in Self.fonts {
            let font = LoomTextMeasure.font(fontValue)
            for text in Self.samples {
                let measured = LoomTextMeasure.measure(text, font: fontValue, maxWidth: width.isFinite && width < 1e10 ? .double(Double(width)) : nil, lineLimit: limit.map { .int($0) })
                let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.textColor])
                let legacy = TextSystem.shapeAttributedText(attributed, maxWidth: width, alignment: .leading, lineLimit: limit)
                XCTAssertEqual(measured[0], Double(legacy?.size.width ?? 0), accuracy: 0.01, "\(text) \(fontValue)")
                XCTAssertEqual(measured[1], Double(legacy?.size.height ?? 0), accuracy: 0.01, "\(text) \(fontValue)")
                XCTAssertEqual(Int(measured[2]), legacy?.lines.count ?? 0, "\(text) \(fontValue)")
            }
        }
    }

    func testFontRecordMatchesThemeFonts() {
        let rounded = LoomTextMeasure.font(.record(["size": .int(12), "weight": .string("semibold"), "design": .string("rounded")]))
        XCTAssertEqual(rounded.fontName, LoomTheme.light.font(FontSpec(size: 12, weight: "semibold", design: FontSpec.designCode(.string("rounded")))).fontName)
        XCTAssertEqual(LoomTextMeasure.font(.int(13)), NSFont.systemFont(ofSize: 13))
    }

    func testDocumentReadsMeasureInARenderedView() throws {
        let source = """
        import text
        VStack {
            let size = text.measure("Sample Contact", ["size": 26, "weight": "medium"], 300)
            Text(str(size[0])).id("w")
            Text(str(size[1])).id("h")
            Text(str(size[2])).id("n")
            Text(str(text.measure("", 13)[0])).id("empty")
        }
        """
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: doc, theme: .light, frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        view.updateNow()
        let expected = LoomTextMeasure.measure("Sample Contact", font: .record(["size": .int(26), "weight": .string("medium")]), maxWidth: .int(300), lineLimit: nil)
        var texts: [String: String] = [:]
        view.runtime.root.forEachDescendant { if !$0.style.id.isEmpty { texts[$0.style.id] = $0.style.text } }
        XCTAssertEqual(texts["w"], Value.double(expected[0]).text)
        XCTAssertEqual(texts["h"], Value.double(expected[1]).text)
        XCTAssertEqual(texts["n"], "1")
        XCTAssertEqual(texts["empty"], "0")
    }

    func testClustersCoverLigaturesEmojiArabicAndTheTruncationToken() {
        let font = LoomTextMeasure.font(.record(["size": .int(15), "weight": .string("semibold")]))
        let family = LoomTextMeasure.clusters("Hi 👨‍👩‍👧‍👦 🇺🇸", font: font, maxWidth: .greatestFiniteMagnitude, lineLimit: nil)
        XCTAssertEqual(family.map(\.text), ["H", "i", " ", "👨‍👩‍👧‍👦", " ", "🇺🇸"])
        XCTAssertNotEqual(family[3].fontName, family[0].fontName)
        let line = LoomTextMeasure.shape("Hi 👨‍👩‍👧‍👦 🇺🇸", font: font, maxWidth: .greatestFiniteMagnitude, lineLimit: nil)!.lines[0]
        let total = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        XCTAssertEqual(family.reduce(0) { $0 + $1.advance }, total, accuracy: 0.01)
        for (a, b) in zip(family, family.dropFirst()) { XCTAssertEqual(a.x + a.advance, b.x, accuracy: 0.01) }

        let menlo = NSFont(name: "Menlo", size: 14)!
        let ligature = LoomTextMeasure.clusters("affix", font: NSFont(name: "Times New Roman", size: 20) ?? menlo, maxWidth: .greatestFiniteMagnitude, lineLimit: nil)
        XCTAssertEqual(ligature.map(\.text).joined(), "affix")
        XCTAssertEqual(ligature.reduce(0) { $0 + $1.length }, 5)

        let arabic = LoomTextMeasure.clusters("محمد عبد الله", font: font, maxWidth: .greatestFiniteMagnitude, lineLimit: nil)
        XCTAssertEqual(arabic.reduce(0) { $0 + $1.length }, ("محمد عبد الله" as NSString).length)
        XCTAssertEqual(arabic.map(\.x), arabic.map(\.x).sorted())

        let cut = LoomTextMeasure.clusters("Anna-Maria Kowalski-Brandt", font: font, maxWidth: 90, lineLimit: 1)
        XCTAssertEqual(cut.last?.text, "…")
        XCTAssertEqual(cut.last?.token, true)
        XCTAssertLessThanOrEqual((cut.last?.x ?? 0) + (cut.last?.advance ?? 0), 90.01)

        let lines = LoomTextMeasure.clusters("one two three four", font: font, maxWidth: 50, lineLimit: nil)
        let measured = LoomTextMeasure.measure("one two three four", font: .record(["size": .int(15), "weight": .string("semibold")]), maxWidth: .int(50), lineLimit: nil)
        XCTAssertEqual(Double((lines.map(\.line).max() ?? 0) + 1), measured[2])
        let legacy = TextSystem.shapeAttributedText(NSAttributedString(string: "one two three four", attributes: [.font: font]), maxWidth: 50, alignment: .leading)!
        for c in lines { XCTAssertEqual(c.baseline, legacy.origins[c.line].y, accuracy: 0.001) }
    }

    func testFontRecordNameSelectsANamedFont() {
        let menlo = LoomTextMeasure.font(.record(["size": .double(11.5), "name": .string("Menlo-Regular")]))
        XCTAssertEqual(menlo.fontName, "Menlo-Regular")
        XCTAssertEqual(menlo.pointSize, 11.5)
        let measured = LoomTextMeasure.measure("UQAR EBVW", font: .record(["size": .double(11.5), "name": .string("Menlo-Regular")]), maxWidth: nil, lineLimit: nil)
        let legacy = TextSystem.shapeAttributedText(NSAttributedString(string: "UQAR EBVW", attributes: [.font: NSFont(name: "Menlo-Regular", size: 11.5)!]), maxWidth: .greatestFiniteMagnitude, alignment: .leading)!
        XCTAssertEqual(measured[0], Double(legacy.size.width), accuracy: 0.01)
        XCTAssertEqual(LoomTextMeasure.font(.record(["size": .int(13), "name": .string("NoSuchFont-Regular")])), NSFont.systemFont(ofSize: 13))
    }

    func testClustersMatchTheGlyphsARenderedTextDraws() throws {
        for (source, font) in [("Kowalski office", "font(size: 15, weight: .semibold)"), ("Hi 👨‍👩‍👧‍👦 🇺🇸 ok", "font(size: 15, weight: .semibold)"), ("UQAR EBVW 7c2G", "font(size: 13)")] {
            let doc = try Document(data: LoomCompiler.compile("ZStack { Text(\"\(source)\").\(font).id(\"t\") }").encoded())
            let view = LoomView(document: doc, theme: .light, frame: NSRect(x: 0, y: 0, width: 600, height: 200))
            view.updateNow()
            var box: TextBox?
            view.runtime.root.forEachDescendant { if $0.style.id == "t" { box = $0.textLayout as? TextBox } }
            let rendered = try XCTUnwrap(box)
            let pens = TextPathLetters.pens(rendered)
            let record: Value = font.contains("semibold") ? .record(["size": .int(15), "weight": .string("semibold")]) : .int(13)
            let clusters = LoomTextMeasure.clusters(source, font: LoomTextMeasure.font(record), maxWidth: .greatestFiniteMagnitude, lineLimit: nil)
            XCTAssertEqual(clusters.count, pens.count, source)
            for c in clusters {
                let pen = try XCTUnwrap(pens[TextPathLetters.PenKey(line: 0, location: c.location)], "\(source) \(c.text)")
                XCTAssertEqual(c.x, pen.x, accuracy: 0.01, "\(source) \(c.text)")
                XCTAssertEqual(c.advance, pen.advance, accuracy: 0.01, "\(source) \(c.text)")
            }
        }
    }
}
