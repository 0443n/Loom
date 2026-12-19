import XCTest
import LoomCore
@testable import LoomNavigation

final class NavigationLayoutTests: XCTestCase {
    func testLayoutTokensDriveBothSwipeAndTransitionAndRestoreDefaults() {
        defer { LoomNavigationStage.installLayoutTokens([:]) }
        LoomNavigationStage.installLayoutTokens(["navigationDepth": 4, "modalShadowRadius": 8])
        XCTAssertEqual(LoomNavigationStage.retreat(width: 600, fullSlide: false), -150)
        XCTAssertEqual(LoomNavigationStage.swipePosition(delta: 200, width: 600, activeX: 0, previousX: -150, fullSlide: false).previous, -100)
        XCTAssertEqual(LoomModalTransition.shadowRadius, 8)
        LoomNavigationStage.installLayoutTokens([:])
        XCTAssertEqual(LoomNavigationStage.retreat(width: 600, fullSlide: false), -200)
        XCTAssertEqual(LoomModalTransition.shadowRadius, 20)
    }

    func testMorphSamplesCoverBothEndsAndRetainLiveControlExposure() throws {
        let settings: Value = .record(["cw": 300, "ch": 400, "mw": 300, "mh": 400, "control": true,
            "transparent": false, "start": 12, "end": 20, "shadow": 0.26, "border": 1, "ax": 0.5, "ay": 0.5])
        let samples: Value = .list([.list([40, 40, 0, .null]), .list([40, 40, 0, 0]), .list([300, 400, 1, 1])])
        let layout = NavigationLayout.evaluate("morph", [samples, settings])
        let frames = try XCTUnwrap(layout["frames"]?.asList)
        XCTAssertEqual(frames.count, 3)
        guard case let .record(first) = frames.first, case let .record(live) = frames[1], case let .record(last) = frames.last else { return XCTFail() }
        XCTAssertEqual(first.dimension("radius"), 12)
        XCTAssertEqual(first.dimension("paper"), 0)
        XCTAssertEqual(live.dimension("paper"), 1)
        XCTAssertEqual(last.dimension("control"), 0)
        XCTAssertEqual(last.dimension("alpha"), 1)
        XCTAssertEqual(last.dimension("scale"), 1)
        XCTAssertEqual(last.dimension("shadow"), 0.26, accuracy: 0.00001)
        XCTAssertEqual(last.dimension("y"), 200)
    }
}
