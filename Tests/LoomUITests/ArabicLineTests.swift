import AppKit
import CoreText
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ArabicLineTests: XCTestCase {
    private func rows(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) throws -> [ClosedRange<Int>?] {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: LoomRasterSpace.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(ctx)
        let bytes = [UInt8](try XCTUnwrap(ctx.makeImage()?.dataProvider?.data) as Data)
        return (0 ..< width).map { x in
            let inked = (0 ..< height).filter { bytes[($0 * width + x) * 4 + 3] > 100 }
            return inked.first.map { $0 ... inked[inked.count - 1] }
        }
    }

    func testAPlainArabicLineKeepsEveryWordOnTheBaseline() throws {
        var font = FontSpec()
        font.size = 13
        let box = TextSystem(theme: .light).box(for: TextKey(text: "مرحبا كيف حالك اليوم يا صديقي وكيف حال", font: font, lineLimit: 1, align: .start, strike: false, underline: false))
        let line = try XCTUnwrap(box.lines.first), o = try XCTUnwrap(box.origins.first), black = CGColor(gray: 0, alpha: 1)
        for scale in [1, 2] {
            let width = 280 * scale, height = 30 * scale
            let drawn = try rows(width, height) { ctx in
                ctx.translateBy(x: 0, y: CGFloat(height))
                ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
                box.draw(in: ctx, color: black, height: 30, backingScale: CGFloat(scale))
            }
            let expected = try rows(width, height) { ctx in
                ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                ctx.setFillColor(black)
                ctx.textPosition = CGPoint(x: o.x, y: 30 - o.y)
                CTLineDraw(line, ctx)
            }
            XCTAssertGreaterThan(expected.compactMap { $0 }.count, 60 * scale)
            let words = (Int(o.x) + 106) * scale ..< (Int(o.x) + 160) * scale
            func extent(_ rows: [ClosedRange<Int>?]) -> [Int] { [rows[words].compactMap { $0?.lowerBound }.min() ?? 0, rows[words].compactMap { $0?.upperBound }.max() ?? 0] }
            for (a, b) in zip(extent(drawn), extent(expected)) { XCTAssertLessThanOrEqual(abs(a - b), 1, "the words to the right of the drifting one at \(scale)") }
        }
    }

    func testOnlyLinesWhoseVerticalAdvancesDriftAreDrawnRunByRun() {
        func line(_ text: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13)])) }
        XCTAssertTrue(TextBox.drifts(line("اليوم يا صديقي")))
        for text in ["", "Hello, Wörld fi 12:34", "Привет 👋 你好", "שלום עולם", "नमस्ते", "สวัสดีครับ", "مرحبا"] { XCTAssertFalse(TextBox.drifts(line(text)), text) }
    }
}
