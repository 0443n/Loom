import XCTest
import LoomCore
@testable import LoomUI

final class GlassTouchPlanTests: XCTestCase {
    func testStretchIdentityWhenNotTracking() {
        XCTAssertEqual(LoomGlassTouchPlan.stretch(size: CGSize(width: 100, height: 40), tracking: false, delta: CGPoint(x: 20, y: 10)), .identity)
    }

    func testStretchUniformScaleAtZeroDelta() {
        let result = LoomGlassTouchPlan.stretch(size: CGSize(width: 200, height: 40), tracking: true, delta: .zero)
        XCTAssertEqual(result.scaleX, 1.02, accuracy: 0.0001)
        XCTAssertEqual(result.scaleY, 1.02, accuracy: 0.0001)
        XCTAssertEqual(result.tx, 0, accuracy: 0.0001)
        XCTAssertEqual(result.ty, 0, accuracy: 0.0001)
    }

    func testStretchHorizontalAndVerticalDirections() {
        let right = LoomGlassTouchPlan.stretch(size: CGSize(width: 100, height: 50), tracking: true, delta: CGPoint(x: 40, y: 0))
        XCTAssertGreaterThan(right.scaleX, right.scaleY)
        XCTAssertGreaterThan(right.tx, 0)
        XCTAssertEqual(right.ty, 0, accuracy: 0.0001)

        let down = LoomGlassTouchPlan.stretch(size: CGSize(width: 100, height: 50), tracking: true, delta: CGPoint(x: 0, y: 40))
        XCTAssertGreaterThan(down.scaleY, down.scaleX)
        XCTAssertEqual(down.tx, 0, accuracy: 0.0001)
        XCTAssertGreaterThan(down.ty, 0)
    }

    func testStretchClampsZeroSize() {
        let result = LoomGlassTouchPlan.stretch(size: .zero, tracking: true, delta: .zero)
        XCTAssertEqual(result.scaleX, 5, accuracy: 0.0001)
        XCTAssertEqual(result.scaleY, 5, accuracy: 0.0001)
    }
}
