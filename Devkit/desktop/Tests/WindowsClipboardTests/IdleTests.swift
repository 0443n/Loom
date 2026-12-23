#if os(Windows) && LOOM_PLATFORM_SERVICES
import Foundation
import WinSDK
import XCTest
@testable import WindowsClipboard

final class IdleTests: XCTestCase {
    func testIdleTimeOfTheRunningSession() throws {
        guard ProcessInfo.processInfo.environment["LOOM_IDLE_SMOKE"] != nil else { throw XCTSkip("LOOM_IDLE_SMOKE is not set") }
        let idle = WindowsPlatform.systemIdleTime()
        movePointer()
        XCTAssertLessThan(idle.current, 1)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(idle.current, 2, accuracy: 0.8)
        movePointer()
        XCTAssertLessThan(idle.current, 1)
    }

    private func movePointer() {
        mouse_event(DWORD(MOUSEEVENTF_MOVE), 5, 5, 0, 0)
        Thread.sleep(forTimeInterval: 0.2)
    }
}
#endif
