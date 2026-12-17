import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class TextKerningTests: XCTestCase {
    private func box(_ source: String, width: CGFloat = 600) throws -> (TextBox, LoomView) {
        let doc = try Document(data: LoomCompiler.compile("ZStack(alignment: .topLeading) { \(source) }").encoded())
        let view = LoomView(document: doc, theme: .light, frame: NSRect(x: 0, y: 0, width: width, height: 200))
        view.updateNow()
        var found: TextBox?
        view.runtime.root.forEachDescendant { if $0.style.id == "t" { found = $0.textLayout as? TextBox } }
        return (try XCTUnwrap(found), view)
    }

    private func positions(_ line: CTLine) -> [CGFloat] {
        var out: [CGFloat] = []
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let n = CTRunGetGlyphCount(run)
            var p = [CGPoint](repeating: .zero, count: n)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &p)
            out += p.map(\.x)
        }
        return out
    }

    func testKerningMatchesAttributedStringKern() throws {
        for (text, kern) in [("0000 0000 0000", 0.9), ("UQAR EBVW 7c2G", 0.55), ("Sakura Foxes", -0.4)] {
            let (kerned, _) = try box("Text(\"\(text)\").font(size: 13).kerning(\(kern)).id(\"t\")")
            let (plain, _) = try box("Text(\"\(text)\").font(size: 13).id(\"t\")")
            let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13), .kern: CGFloat(kern)])
            let host = try XCTUnwrap(TextSystem.shapeAttributedText(attributed, maxWidth: .greatestFiniteMagnitude, alignment: .leading))
            XCTAssertEqual(kerned.size.width, host.size.width, accuracy: 0.01, text)
            XCTAssertEqual(kerned.size.height, plain.size.height, text)
            XCTAssertEqual(kerned.origins.first?.y ?? -1, host.origins.first?.y ?? -2, accuracy: 0.01, text)
            let got = positions(try XCTUnwrap(kerned.lines.first))
            let want = positions(try XCTUnwrap(host.lines.first))
            XCTAssertEqual(got.count, want.count, text)
            for (a, b) in zip(got, want) { XCTAssertEqual(a, b, accuracy: 0.001, text) }
            XCTAssertNotEqual(kerned.size.width, plain.size.width, text)
            XCTAssertEqual(Double(kerned.size.width), ceil(LoomTextMeasure.measure(text, font: .record(["size": .int(13), "kern": .double(kern)]), maxWidth: nil, lineLimit: nil, exact: true)[0]), accuracy: 0.01, text)
        }
    }

    func testKerningTruncatesWithAKernedEllipsisAndChangesTheKey() throws {
        let (cut, _) = try box("Text(\"EQDtFpEwcFAEcRe5mLVh2N6C0x\").font(size: 13).kerning(1).lineLimit(1).frame(width: 90).id(\"t\")")
        XCTAssertTrue(cut.truncated)
        XCTAssertLessThanOrEqual(cut.size.width, 90)
        let (a, _) = try box("Text(\"abc\").kerning(1).id(\"t\")")
        let (b, _) = try box("Text(\"abc\").kerning(2).id(\"t\")")
        XCTAssertNotEqual(a.key, b.key)
        XCTAssertLessThan(a.size.width, b.size.width)
    }
}
