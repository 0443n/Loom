import AppKit
import XCTest
import LoomUI

final class ConnectedShapeTests: XCTestCase {
    private let lines = [CGRect(x: -4, y: 3, width: 40, height: 12), CGRect(x: 6, y: 15, width: 20, height: 12)]

    func testInsideAndOutsideCornersAreIndependent() {
        let outer = LoomSelectionShape.connectedPath(lines, outerRadius: 4, innerRadius: 0)
        let inner = LoomSelectionShape.connectedPath(lines, outerRadius: 0, innerRadius: 4)
        XCTAssertFalse(outer.contains(CGPoint(x: -3.5, y: 3.5)))
        XCTAssertTrue(inner.contains(CGPoint(x: -3.5, y: 3.5)))
        XCTAssertFalse(outer.contains(CGPoint(x: 5.5, y: 15.5)))
        XCTAssertTrue(inner.contains(CGPoint(x: 5.5, y: 15.5)))
        XCTAssertTrue(inner.contains(CGPoint(x: 26.5, y: 15.5)))
        XCTAssertTrue(outer.contains(CGPoint(x: 12, y: 15)))
    }

    func testBreakAndStrokeBounds() throws {
        let broken = LoomSelectionShape.connectedPath([lines[0], .zero, lines[1]], outerRadius: 4, innerRadius: 4)
        XCTAssertFalse(broken.contains(CGPoint(x: 6.5, y: 15.5)))
        let result = try XCTUnwrap(LoomSelectionShape.connectedImage(lines, color: NSColor.black.cgColor, scale: 2, inset: 1,
                                                                     outerRadius: 4, innerRadius: 2, strokeWidth: 2))
        XCTAssertEqual(result.origin, CGPoint(x: -6, y: 1))
        XCTAssertEqual(result.image.width, 88)
        XCTAssertEqual(result.image.height, 56)
        XCTAssertNil(LoomSelectionShape.connectedImage([], color: NSColor.black.cgColor, scale: 1, outerRadius: 4, innerRadius: 2))
    }

    func testRasterOriginsAndHandedness() throws {
        for flipped in [true, false] {
            let image = try XCTUnwrap(LoomRaster.image(in: lines[0], scale: 2, flipped: flipped) { context in
                context.setFillColor(NSColor.black.cgColor)
                context.fill(CGRect(x: -4, y: 3, width: 5, height: 4))
            })
            let bitmap = NSBitmapImageRep(cgImage: image)
            XCTAssertEqual(bitmap.colorAt(x: 1, y: 1)?.alphaComponent, flipped ? 1 : 0)
            XCTAssertEqual(bitmap.colorAt(x: 1, y: 22)?.alphaComponent, flipped ? 0 : 1)
        }
    }

    func testRejectsOversizeBeforeIntegerConversion() {
        for value in [CGFloat.infinity, .nan, .greatestFiniteMagnitude, 8193, 0, -1] {
            XCTAssertNil(LoomRaster.image(in: CGRect(x: 0, y: 0, width: value, height: 4), scale: 2) { _ in XCTFail() })
        }
    }
}
