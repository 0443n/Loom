import XCTest
@testable import LoomCore

final class InputEventsTests: XCTestCase {
    private final class Member {}

    func testKeyNames() {
        XCTAssertEqual(LoomKeyNames.navigation(123), "left")
        XCTAssertEqual(LoomKeyNames.navigation(76), "return")
        XCTAssertNil(LoomKeyNames.navigation(0))
        XCTAssertEqual(LoomKeyNames.shortcut(48, characters: nil, modifiers: []), "tab")
        XCTAssertEqual(LoomKeyNames.shortcut(40, characters: "K", modifiers: .command), "k")
        XCTAssertNil(LoomKeyNames.shortcut(40, characters: "k", modifiers: .shift))
        XCTAssertNil(LoomKeyNames.shortcut(40, characters: "é", modifiers: .command))
        XCTAssertEqual(LoomModifierFlags([.control, .shift, .command]).names, .list(["shift", "cmd", "ctrl"]))
    }

    func testDragVelocityUsesRecentSamplesOnly() {
        var samples = LoomDragSamples()
        samples.add(CGPoint(x: 0, y: 0), at: 0)
        samples.add(CGPoint(x: 100, y: 0), at: 1)
        samples.add(CGPoint(x: 110, y: 5), at: 1.05)
        XCTAssertEqual(samples.velocity(at: 1.05).x, 200, accuracy: 0.001)
        XCTAssertEqual(samples.velocity(at: 1.05).y, 100, accuracy: 0.001)
        XCTAssertEqual(samples.velocity(at: 1.2), .zero)
        XCTAssertEqual(samples.last, CGPoint(x: 110, y: 5))
    }

    func testAWeakSetDropsReleasedMembers() {
        var set = LoomWeakSet<Member>()
        let kept = Member()
        set.insert(kept)
        for _ in 0..<100 { set.insert(Member()) }
        XCTAssertEqual(set.live.count, 1)
        XCTAssertTrue(set.contains(kept))
        set.remove(kept)
        XCTAssertFalse(set.contains(kept))
        XCTAssertTrue(set.live.isEmpty)
    }

    func testTheHostClockAdvances() {
        let first = LoomHostClock.now
        XCTAssertGreaterThan(first, 0)
        XCTAssertGreaterThanOrEqual(LoomHostClock.now, first)
    }
}
