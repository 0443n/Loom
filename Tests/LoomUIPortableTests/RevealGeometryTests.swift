import XCTest
@testable import LoomUI

final class RevealGeometryTests: XCTestCase {
    func testCenteredOffsetReturnsNilWhenContentFitsViewport() {
        let geometry = LoomRevealGeometry(viewport: 400, insetTop: 20, insetBottom: 20, contentHeight: 350, scale: 2)
        XCTAssertNil(geometry.centeredOffset(rowY: 100, rowHeight: 40))
    }

    func testCenteredOffsetClampsAndCentersRows() {
        let geometry = LoomRevealGeometry(viewport: 200, insetTop: 10, insetBottom: 10, contentHeight: 1000, scale: 2)
        XCTAssertEqual(geometry.centeredOffset(rowY: 20, rowHeight: 30), 10)
        XCTAssertEqual(geometry.centeredOffset(rowY: 500, rowHeight: 40), 425)
        XCTAssertEqual(geometry.centeredOffset(rowY: 950, rowHeight: 30), 800)
        XCTAssertEqual(geometry.centeredOffset(rowY: 300, rowHeight: 300), 300)
    }

    func testFarRevealCurveOvershootsAndClampsEndpoints() {
        XCTAssertEqual(LoomRevealCurveMath.far.progress(-0.2), 0)
        XCTAssertEqual(LoomRevealCurveMath.far.progress(0), 0)
        XCTAssertGreaterThan(LoomRevealCurveMath.far.progress(0.5), 0.7)
        XCTAssertEqual(LoomRevealCurveMath.far.progress(1), 1)
        XCTAssertEqual(LoomRevealCurveMath.far.progress(1.5), 1)
    }
}
