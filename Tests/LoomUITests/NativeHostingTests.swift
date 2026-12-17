import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

private final class FlippedHost: NSView {
    override var isFlipped: Bool { true }
}

private final class SharedViewControl: LoomNativeControl {
    let view: NSView
    init(_ view: NSView) { self.view = view }
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
}

final class NativeHostingTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.contentView = nil; $0.close() }
        windows = []
        super.tearDown()
    }

    private func host(_ source: String, size: NSSize = NSSize(width: 300, height: 200), configure: (LoomView) -> Void) throws -> (LoomView, FlippedHost) {
        let container = FlippedHost(frame: NSRect(origin: .zero, size: size))
        let view = LoomView(document: try Document(data: LoomCompiler.compile(source).encoded()), frame: container.bounds, trust: .app)
        configure(view)
        container.addSubview(view)
        let window = NSWindow(contentRect: container.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = container
        windows.append(window)
        view.updateNow()
        CATransaction.flush()
        return (view, container)
    }

    func testASharedNativeViewHandedToANewElementInOnePassStaysAttachedAtTheNewFrame() throws {
        let shared = NSView()
        var made = 0
        let (view, _) = try host("""
        state a = true
        ZStack(alignment: .topLeading) {
            if a {
                Media("v").frame(width: 40, height: 40).margin(leading: 10, top: 10).transition("fade/0.3/easeOut|fade/0.3/easeOut").id("a")
            } else {
                Media("v").frame(width: 80, height: 60).margin(leading: 100, top: 20).transition("fade/0.3/easeOut|fade/0.3/easeOut").id("b")
            }
        }.frame(width: 300, height: 200)
        """) { view in
            view.media = { _, _ in
                made += 1
                return SharedViewControl(shared)
            }
        }
        XCTAssertTrue(shared.superview === view)
        XCTAssertEqual(shared.frame, CGRect(x: 10, y: 10, width: 40, height: 40))
        view.runtime.set("a", .bool(false))
        view.updateNow()
        CATransaction.flush()
        XCTAssertEqual(made, 2)
        XCTAssertTrue(shared.superview === view)
        XCTAssertEqual(shared.frame, CGRect(x: 100, y: 20, width: 80, height: 60))
        XCTAssertNil(shared.layer?.animation(forKey: "loom.exit"))
        XCTAssertTrue((shared.layer?.animationKeys() ?? []).allSatisfy { !$0.contains("exit") && !$0.contains("leave") }, "\(shared.layer?.animationKeys() ?? [])")
        view.runtime.set("a", .bool(true))
        view.updateNow()
        CATransaction.flush()
        XCTAssertTrue(shared.superview === view)
        XCTAssertEqual(shared.frame, CGRect(x: 10, y: 10, width: 40, height: 40))
    }
}
