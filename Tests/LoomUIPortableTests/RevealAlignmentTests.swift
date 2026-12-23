import XCTest
@testable import LoomUI

final class RevealAlignmentTests: XCTestCase {
    func testPendingRevealTakeCompletionIsSingleShot() {
        var called = 0
        let pending = LoomPendingReveal(id: "row-1", mode: .minimal(edge: .top, previous: "row-0")) {
            called += 1
        }
        let first = pending.takePlacementCompletion()
        XCTAssertNotNil(first)
        XCTAssertNil(pending.takePlacementCompletion())
        first?()
        XCTAssertEqual(called, 1)
    }

    func testAnimationStartNearAndFarClamping() {
        XCTAssertNil(LoomMinimalRevealMath.animationStart(presentedOffset: nil, target: 100, viewportHeight: 200, maxScrollOffset: 500))

        let near = LoomMinimalRevealMath.animationStart(presentedOffset: 250, target: 100, viewportHeight: 200, maxScrollOffset: 500)
        XCTAssertEqual(near?.offset, 250)
        XCTAssertEqual(near?.near, true)

        let farDown = LoomMinimalRevealMath.animationStart(presentedOffset: 0, target: 400, viewportHeight: 200, maxScrollOffset: 500)
        XCTAssertEqual(farDown?.offset, 200)
        XCTAssertEqual(farDown?.near, false)

        let farUp = LoomMinimalRevealMath.animationStart(presentedOffset: 700, target: 100, viewportHeight: 200, maxScrollOffset: 500)
        XCTAssertEqual(farUp?.offset, 300)
        XCTAssertEqual(farUp?.near, false)
    }

    func testTargetOffsetTopAndBottomEdges() {
        let top = LoomMinimalRevealMath.targetOffset(
            rowMinY: 320,
            rowHeight: 40,
            viewportMinY: 100,
            viewportHeight: 200,
            scrollOffsetY: 100,
            contentSizeHeight: 1000,
            insetTop: 20,
            insetBottom: 10,
            maxScrollOffset: 800,
            edge: .top,
            previousHeight: 30
        )
        XCTAssertEqual(top.offset, 270)
        XCTAssertTrue(top.canAnimate)

        let bottom = LoomMinimalRevealMath.targetOffset(
            rowMinY: 320,
            rowHeight: 40,
            viewportMinY: 100,
            viewportHeight: 200,
            scrollOffsetY: 100,
            contentSizeHeight: 1000,
            insetTop: 20,
            insetBottom: 10,
            maxScrollOffset: 800,
            edge: .bottom,
            previousHeight: 30
        )
        XCTAssertEqual(bottom.offset, 200)
        XCTAssertTrue(bottom.canAnimate)

        let clampedZero = LoomMinimalRevealMath.targetOffset(
            rowMinY: 50,
            rowHeight: 40,
            viewportMinY: 100,
            viewportHeight: 200,
            scrollOffsetY: 0,
            contentSizeHeight: 1000,
            insetTop: 20,
            insetBottom: 0,
            maxScrollOffset: 800,
            edge: .top,
            previousHeight: 10
        )
        XCTAssertEqual(clampedZero.offset, 0)
        XCTAssertFalse(clampedZero.canAnimate)
    }
}
