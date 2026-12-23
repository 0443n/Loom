import XCTest
import LoomCore
@testable import LoomUI

final class KeyframeGeometryMathTests: XCTestCase {
    func testFoldsOffsetChecksMatchingMatrixCount() {
        var k = LoomKeyframes(values: ["x": [0, 10], "y": [0]], duration: 1, repeatCount: 1, autoreverse: false, delay: 0, timing: .named("linear"))
        k.lists["matrix"] = [.list([]), .list([])]
        XCTAssertTrue(LoomKeyframeGeometryMath.foldsOffset(k, "x"))
        XCTAssertFalse(LoomKeyframeGeometryMath.foldsOffset(k, "y"))
        XCTAssertFalse(LoomKeyframeGeometryMath.foldsOffset(k, "scale"))
    }

    func testMaskRectsStandardizesAndHandlesMalformedEntries() {
        var k = LoomKeyframes(values: [:], duration: 1, repeatCount: 1, autoreverse: false, delay: 0, timing: .named("linear"))
        k.lists["maskRect"] = [.list([.double(10), .double(20), .double(-5), .double(30)]), .list([.double(1)])]
        let rects = LoomKeyframeGeometryMath.maskRects(k)
        XCTAssertEqual(rects?.count, 2)
        XCTAssertEqual(rects?[0], CGRect(x: 5, y: 20, width: 5, height: 30))
        XCTAssertEqual(rects?[1], .zero)

        k.lists["maskRect"] = [.list([.double(0), .double(0), .double(10), .double(10)])]
        XCTAssertNil(LoomKeyframeGeometryMath.maskRects(k))
    }

    func testPolygonClipIdentityAndSingularMatrix() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 50)
        let clipRect = CGRect(x: 10, y: 5, width: 40, height: 20)
        let pts = LoomKeyframeGeometryMath.polygon(clipRect, bounds: bounds, anchor: CGPoint(x: 50, y: 25), matrix: .identity)
        XCTAssertEqual(pts.count, 4)
        XCTAssertEqual(pts.map(\.x).min() ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(pts.map(\.x).max() ?? -1, 50, accuracy: 0.001)
        XCTAssertEqual(pts.map(\.y).min() ?? -1, 5, accuracy: 0.001)
        XCTAssertEqual(pts.map(\.y).max() ?? -1, 25, accuracy: 0.001)

        var singular = LoomPlanarMatrix.identity
        singular.m11 = 0
        XCTAssertTrue(LoomKeyframeGeometryMath.polygon(clipRect, bounds: bounds, anchor: CGPoint(x: 50, y: 25), matrix: singular).isEmpty)
    }

    func testPaddedVerticesShiftsAndPadsToLimit() {
        let empty = LoomKeyframeGeometryMath.paddedVertices([], origin: CGPoint(x: 10, y: 20))
        XCTAssertEqual(empty.count, LoomKeyframeGeometryMath.maxVertices)
        XCTAssertEqual(empty.first, .zero)

        let shifted = LoomKeyframeGeometryMath.paddedVertices([CGPoint(x: 15, y: 25), CGPoint(x: 30, y: 40)], origin: CGPoint(x: 10, y: 20), limit: 4)
        XCTAssertEqual(shifted, [CGPoint(x: 5, y: 5), CGPoint(x: 20, y: 20), CGPoint(x: 20, y: 20), CGPoint(x: 20, y: 20)])
    }
}
