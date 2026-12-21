import XCTest
import LoomCore
@testable import LoomUI

final class ChromeLayoutPlanTests: XCTestCase {
    func testChromeLayoutPlanEvaluatesNavigationAndModalRules() {
        let bar = ContainerLayout.evaluate("navigationBar", [.bool(true), .string("close"), .string("Close"), .bool(true), .string("Profile"), .string("online"), .null])
        XCTAssertEqual(bar["back"], .record(["kind": .string("close"), "label": .string("Close")]))
        let plain = ContainerLayout.evaluate("navigationBar", [.bool(false), .string("back"), .string(""), .bool(false), .string("Profile"), .string("online"), .list([])])
        XCTAssertEqual(plain["title"], .string("Profile"))
        XCTAssertEqual(plain["actions"], .list([]))
        let rect = ContainerLayout.controller(CGRect(x: 4, y: 8, width: 620, height: 440), bar: 64, leading: 200)
        XCTAssertEqual(rect, CGRect(x: 4, y: 8, width: 420, height: 376))
        let push = ContainerLayout.evaluate("navigationPush", [.bool(true), .int(2), .bool(false), .bool(false), .bool(true), .bool(false), .bool(false), .bool(true)])
        XCTAssertEqual(push["replace"], .bool(false))
        XCTAssertEqual(push["animated"], .bool(true))
        let primary = ContainerLayout.evaluate("navigationPush", [.bool(true), .int(2), .bool(false), .bool(false), .bool(true), .bool(false), .bool(true), .bool(true)])
        XCTAssertEqual(primary["replace"], .bool(true))
        XCTAssertEqual(primary["animated"], .bool(false))
        let locked = ContainerLayout.evaluate("navigationKey", [.bool(true), .bool(true), .int(2)])
        XCTAssertEqual(locked["consume"], .bool(true))
        XCTAssertEqual(locked["forward"], .bool(false))
        let target = ContainerLayout.evaluate("navigationTarget", [.int(3), .int(1), .bool(false), .bool(false), .string("index")])
        XCTAssertEqual(target["target"], .int(1))
    }
}
