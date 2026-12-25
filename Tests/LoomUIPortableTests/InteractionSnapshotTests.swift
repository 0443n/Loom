import LoomCore
import LoomGeometry
import XCTest
@testable import LoomUI

final class InteractionSnapshotTests: XCTestCase {
    func testAHoldChangesOnceAndOnlyForAnAttachedProxy() {
        var hold = LoomInteractionHold()
        XCTAssertNil(hold.change(isHidden: false, opacity: 1, isAttached: true))
        XCTAssertEqual(hold.change(isHidden: true, opacity: 1, isAttached: true), true)
        XCTAssertNil(hold.change(isHidden: true, opacity: 0, isAttached: true))
        XCTAssertNil(hold.change(isHidden: false, opacity: 0, isAttached: true))
        XCTAssertEqual(hold.change(isHidden: false, opacity: nil, isAttached: true), false)
        XCTAssertNil(hold.change(isHidden: true, opacity: 1, isAttached: false))
        XCTAssertFalse(hold.isHeld)
    }

    func testTheCanvasCoversTheElementAndTurnsItUpright() throws {
        let canvas = try XCTUnwrap(LoomInteractionCanvas(CGRect(x: 10, y: 20, width: 30.25, height: 8), scale: 2))
        XCTAssertEqual([canvas.width, canvas.height], [61, 16])
        XCTAssertEqual(canvas.region, CGRect(x: 10, y: 20, width: 30.5, height: 8))
        XCTAssertEqual(LoomInteractionCanvas(CGRect(x: 10, y: 20.25, width: 30, height: 7.75), scale: 1)?.region, CGRect(x: 10, y: 20, width: 30, height: 8))
        XCTAssertEqual(CGPoint(x: 10, y: 20).applying(canvas.transform), CGPoint(x: 0, y: 16))
        XCTAssertEqual(CGPoint(x: 40, y: 28).applying(canvas.transform), CGPoint(x: 60, y: 0))
        let uneven = try XCTUnwrap(LoomInteractionCanvas(CGRect(x: 0, y: 0, width: 34.8, height: 65.7), scale: 1.75))
        XCTAssertEqual([uneven.width, uneven.height], [61, 115])
        XCTAssertEqual([LoomBitmapPlan.side(uneven.region.width, scale: 1.75), LoomBitmapPlan.side(uneven.region.height, scale: 1.75)], [61, 115])
        XCTAssertNil(LoomInteractionCanvas(CGRect(x: 0, y: 0, width: 0, height: 8), scale: 2))
        XCTAssertNil(LoomInteractionCanvas(CGRect(x: 0, y: 0, width: 8, height: 0), scale: 2))
    }

    func testAHostedPictureComesFirstThenTheOwnOneThenTheDrawing() {
        func image(supplied: String??, hasChildren: Bool = false, contents: String?) -> String? {
            LoomInteractionPicture(supplied: supplied, hasChildren: hasChildren, contents: contents).image { "drawn" }
        }
        XCTAssertEqual(image(supplied: .some("hosted"), contents: "own"), "hosted")
        XCTAssertNil(image(supplied: .some(nil), contents: "own"))
        XCTAssertEqual(image(supplied: nil, contents: "own"), "own")
        XCTAssertEqual(image(supplied: nil, hasChildren: true, contents: "own"), "drawn")
        XCTAssertEqual(image(supplied: nil, contents: nil), "drawn")
    }

    func testAHiddenElementIsShownOnlyWhileItIsDrawn() {
        var steps: [String] = []
        func draw(isHidden: Bool) -> Int {
            LoomInteractionRules.whileShown(isHidden, { steps.append($0 ? "hide" : "show") }) {
                steps.append("draw")
                return 7
            }
        }
        XCTAssertEqual(draw(isHidden: true), 7)
        XCTAssertEqual(steps, ["show", "draw", "hide"])
        XCTAssertEqual(draw(isHidden: false), 7)
        XCTAssertEqual(steps, ["show", "draw", "hide", "draw"])
    }
}
