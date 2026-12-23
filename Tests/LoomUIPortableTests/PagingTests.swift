import XCTest
import LoomCore
@testable import LoomUI

final class PagingTests: XCTestCase {
    func testAHorizontalSwipePagesAndSwallowsItsMomentum() {
        var paging = LoomPaging()
        var step = paging.handle(InputEventStub(dx: -12, dy: 2, phase: .began, at: 1), inverted: false) { $0 > 0 }
        guard case .begin(let begun) = step.step else { return XCTFail("\(step)") }
        XCTAssertTrue(step.consumed)
        XCTAssertEqual(begun, 12)
        XCTAssertTrue(paging.isPaging)
        step = paging.handle(InputEventStub(dx: -8, phase: .changed, at: 1.05), inverted: false) { _ in false }
        guard case .track(let delta) = step.step else { return XCTFail("\(step)") }
        XCTAssertEqual(delta, 8)
        step = paging.handle(InputEventStub(phase: .ended, at: 1.08), inverted: false) { _ in false }
        guard case .release(let velocity) = step.step else { return XCTFail("\(step)") }
        XCTAssertEqual(velocity, 250, accuracy: 0.001)
        XCTAssertTrue(paging.handle(InputEventStub(dx: -5, momentum: .changed), inverted: false) { _ in true }.consumed)
        XCTAssertTrue(paging.handle(InputEventStub(momentum: .ended), inverted: false) { _ in true }.consumed)
        XCTAssertFalse(paging.handle(InputEventStub(dx: -5, momentum: .changed), inverted: false) { _ in true }.consumed)
    }

    func testAVerticalGestureIsLeftToTheScroll() {
        var paging = LoomPaging()
        XCTAssertFalse(paging.handle(InputEventStub(dx: 1, dy: 9, phase: .began), inverted: false) { _ in true }.consumed)
        XCTAssertFalse(paging.handle(InputEventStub(dx: 90, phase: .changed), inverted: false) { _ in true }.consumed)
        XCTAssertFalse(paging.isPaging)
    }

    func testInvertedInputFlipsTheDelta() {
        var paging = LoomPaging()
        let step = paging.handle(InputEventStub(dx: 12, phase: .began), inverted: true) { $0 > 0 }
        guard case .begin(let delta) = step.step else { return XCTFail("\(step)") }
        XCTAssertEqual(delta, 12)
    }
}
