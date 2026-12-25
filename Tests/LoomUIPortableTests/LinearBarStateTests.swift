import XCTest
import LoomCore
@testable import LoomUI

final class LinearBarStateTests: XCTestCase {
    func testAPictureLoadsOnANewNameOrAnotherScaleOnly() {
        var picture = LoomLinearPicture()
        XCTAssertFalse(picture.needsUpdate(to: "", scale: 2, shownScale: 1))
        XCTAssertTrue(picture.needsUpdate(to: "knob", scale: 2, shownScale: 1))
        XCTAssertEqual(picture.load { $0 + "@2x" }, "knob@2x")
        XCTAssertTrue(picture.isShown)
        XCTAssertFalse(picture.needsUpdate(to: "knob", scale: 2, shownScale: 2))
        XCTAssertTrue(picture.needsUpdate(to: "knob", scale: 1, shownScale: 2))
    }

    func testAMissingPictureIsNotShownAndNotAskedAgainForItsScale() {
        var picture = LoomLinearPicture()
        XCTAssertTrue(picture.needsUpdate(to: "gone", scale: 2, shownScale: 1))
        XCTAssertNil(picture.load { (_: String) -> Int? in nil })
        XCTAssertFalse(picture.isShown)
        XCTAssertFalse(picture.needsUpdate(to: "gone", scale: 2, shownScale: 1))
        picture.forget()
        XCTAssertTrue(picture.needsUpdate(to: "gone", scale: 2, shownScale: 1))
    }

    func testAnEmptyNameHidesThePictureWithoutLoading() {
        var picture = LoomLinearPicture()
        _ = picture.needsUpdate(to: "knob", scale: 1, shownScale: 1)
        _ = picture.load { _ in 1 }
        XCTAssertTrue(picture.needsUpdate(to: "", scale: 1, shownScale: 1))
        XCTAssertNil(picture.load { (_: String) -> Int? in XCTFail(); return 1 })
        XCTAssertFalse(picture.isShown)
    }

    func testPaintChangesWithAnyOfItsSources() {
        func paint(_ tint: String?, _ background: String?, _ fetching: Value, _ preview: Value) -> LoomLinearPaint {
            LoomLinearPaint(tint: tint.flatMap { ColorRef(.string($0)) }, background: background.flatMap { ColorRef(.string($0)) }, fetching: fetching, preview: preview)
        }
        let base = paint("accent", nil, .null, .null)
        XCTAssertEqual(base, paint("accent", nil, .null, .null))
        XCTAssertNotEqual(base, paint("text", nil, .null, .null))
        XCTAssertNotEqual(base, paint("accent", "text", .null, .null))
        XCTAssertNotEqual(base, paint("accent", nil, .string("text"), .null))
        XCTAssertNotEqual(base, paint("accent", nil, .null, .string("text")))
    }
}
