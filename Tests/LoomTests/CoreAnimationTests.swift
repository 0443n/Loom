import LoomCoreAnimation
import XCTest

final class CoreAnimationTests: XCTestCase {
    func testDelayedCopiesShareTheSameClock() throws {
        let frame = LoomAnimationTransaction(targetTime: 12.25)
        let track = LoomScalarTrack(.strokeStart, .keyframes([.init(0, 0), .init(0.5, 1), .init(1, 0)]), duration: 2, repeats: true)
        XCTAssertEqual(track.sample(elapsed: try XCTUnwrap(frame.elapsed(since: 10))), 0.25)
        XCTAssertEqual(track.sample(elapsed: try XCTUnwrap(frame.elapsed(since: 10, replica: 3, delay: 0.5))), 0.75)
        XCTAssertEqual(track.sample(elapsed: -1), 0)
        XCTAssertEqual(track.sample(elapsed: 2), 0)
        XCTAssertNil(LoomAnimationTransaction().elapsed(since: 0))
    }

    func testEasingAndInvalidTracks() throws {
        let fade = LoomScalarTrack(.opacity, .tween(1, 0), duration: 1, curve: .easeOut)
        XCTAssertEqual(try XCTUnwrap(fade.sample(elapsed: 0.5)), 0.31536, accuracy: 0.00001)
        XCTAssertEqual(fade.sample(elapsed: 3), 0)
        let trim = LoomScalarTrack(.strokeEnd, .tween(0, 1), duration: 2, curve: .easeInOut)
        XCTAssertEqual(try XCTUnwrap(trim.sample(elapsed: 1)), 0.5, accuracy: 0.000001)
        XCTAssertNil(trim.sample(elapsed: .nan))
        XCTAssertFalse(LoomScalarTrack(.rotation, .tween(0, 1), duration: 0).isValid)
        XCTAssertFalse(LoomScalarTrack(.opacity, .keyframes([.init(0, 0), .init(0, 1), .init(1, 1)]), duration: 1).isValid)
    }
}
