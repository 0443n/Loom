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
}
