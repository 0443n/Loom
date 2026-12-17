import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ChildDocumentTests: XCTestCase {
    var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.contentView = nil; $0.close() }
        windows = []
    }

    private func card() throws -> Document {
        try LoomCompiler.compile("""
        state title = ""
        state taps = 0
        on bump(by) { taps += by }
        Text(title).onTap { taps += 1 }.fillWidth().fillHeight().id("title")
        """)
    }

    private func makeParent(trust: LoomTrust = .app, childTrust: LoomTrust = .user) throws -> LoomView {
        let doc = try LoomCompiler.compile("""
        state name = "Alpha"
        state shown = true
        VStack {
            Text("Wallet")
            if shown { Media("wallet.card", state: ["title": name]).frame(width: 200, height: 80).id("card") }
        }
        """)
        let view = LoomView(document: doc, frame: NSRect(x: 0, y: 0, width: 300, height: 200), trust: trust)
        view.childDocuments["wallet.card"] = LoomChildDocument(document: try card(), trust: childTrust)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        view.updateNow()
        return view
    }

    func testTheChildDocumentIsPlacedAsAnElementWithItsOwnRuntimeAndState() throws {
        let view = try makeParent()
        let child = try XCTUnwrap(view.childView(id: "card"))
        XCTAssertTrue(child.isDescendant(of: view))
        XCTAssertFalse(child.runtime === view.runtime)
        XCTAssertEqual(child.runtime.value(of: "title"), .string("Alpha"))
        XCTAssertEqual(child.frame.size, CGSize(width: 200, height: 80))
        view.runtime.set("name", .string("Beta"))
        view.updateNow()
        XCTAssertTrue(view.childView(id: "card") === child)
        XCTAssertEqual(child.runtime.value(of: "title"), .string("Beta"))
        XCTAssertTrue(child.runtime.handle("bump", [.int(5)]))
        XCTAssertEqual(child.runtime.value(of: "taps"), .int(5))
    }

    func testTheChildNeverRunsAboveTheTrustItWasGivenOrTheParents() throws {
        XCTAssertEqual(try makeParent(trust: .app, childTrust: .user).childView(id: "card")?.trust, .user)
        XCTAssertEqual(try makeParent(trust: .user, childTrust: .app).childView(id: "card")?.trust, .user)
    }

    func testTheChildIsRemovedWithItsElement() throws {
        let view = try makeParent()
        let child = try XCTUnwrap(view.childView(id: "card"))
        view.runtime.set("shown", .bool(false))
        view.updateNow()
        XCTAssertNil(view.childView(id: "card"))
        XCTAssertNil(child.superview)
    }

    func testThemeChangesKeepTheChildAndItsStateAndReachIt() throws {
        let view = try makeParent()
        let child = try XCTUnwrap(view.childView(id: "card"))
        XCTAssertTrue(child.runtime.handle("bump", [.int(2)]))
        view.theme = .dark
        view.updateNow()
        XCTAssertTrue(view.childView(id: "card") === child)
        XCTAssertEqual(child.runtime.value(of: "taps"), .int(2))
        XCTAssertEqual(child.theme.isDark, true)
    }

    func testAChildWithoutAHeightTakesItsDocumentsHeight() throws {
        let doc = try LoomCompiler.compile("""
        VStack(spacing: 0) { Media("wallet.card", state: ["title": "A"]).fillWidth().id("card"); Text("below").id("below") }
        """)
        let view = LoomView(document: doc, frame: NSRect(x: 0, y: 0, width: 300, height: 400), trust: .app)
        view.childDocuments["wallet.card"] = LoomChildDocument(document: try LoomCompiler.compile("""
        state title = ""
        VStack(spacing: 0) { Text(title); Rect().frame(height: 120) }.fillWidth()
        """))
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        view.updateNow()
        let child = try XCTUnwrap(view.childView(id: "card"))
        XCTAssertEqual(child.frame.width, 300)
        XCTAssertGreaterThan(child.frame.height, 120)
        XCTAssertTrue(view.pendingChildViews.isEmpty)
    }
}
