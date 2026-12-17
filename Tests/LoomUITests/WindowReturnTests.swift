import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

private final class ShownWindow: NSWindow {
    override var isVisible: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { .visible }
}

final class WindowReturnTests: XCTestCase {
    private func window(_ view: NSView) -> NSWindow {
        let window = ShownWindow(contentRect: NSRect(x: 80, y: 80, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: view.frame)
        window.contentView?.addSubview(view)
        addTeardownBlock { window.close() }
        return window
    }

    private func timed() throws -> LoomView {
        let view = LoomView(document: try LoomCompiler.compile("""
        state fired = false
        state ticks = 0
        on run { after(0.2) { fired = true } every(0.04) { ticks += 1 } }
        Text(fired ? "yes" : "no")
        """), frame: NSRect(x: 0, y: 0, width: 200, height: 100), trust: .app)
        return view
    }

    private func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    func testTimersSurviveAReturnInTheSameTurn() throws {
        let view = try timed(), window = window(view), host = try XCTUnwrap(window.contentView)
        XCTAssertTrue(view.runtime.handle("run", []))
        spin(0.05)
        view.removeFromSuperview()
        XCTAssertNil(view.window)
        host.addSubview(view)
        let ticks = view.runtime.value(of: "ticks")?.asInt ?? 0
        spin(0.3)
        XCTAssertEqual(view.runtime.value(of: "fired"), .bool(true))
        XCTAssertGreaterThan(view.runtime.value(of: "ticks")?.asInt ?? 0, ticks)
    }

    func testTimersEndWhenTheViewStaysOutOfAWindow() throws {
        let view = try timed(), window = window(view), host = try XCTUnwrap(window.contentView)
        XCTAssertTrue(view.runtime.handle("run", []))
        spin(0.05)
        view.removeFromSuperview()
        spin(0.02)
        let ticks = view.runtime.value(of: "ticks")
        host.addSubview(view)
        spin(0.3)
        XCTAssertEqual(view.runtime.value(of: "fired"), .bool(false), "a later return does not bring the timers back")
        XCTAssertEqual(view.runtime.value(of: "ticks"), ticks)
        XCTAssertTrue(view.runtime.handle("run", []))
        spin(0.3)
        XCTAssertEqual(view.runtime.value(of: "fired"), .bool(true), "new timers run after the return")
    }
}
