import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ScrollRevealGapTests: XCTestCase {
    private func stage() throws -> (LoomView, Element) {
        let view = LoomView(document: try LoomCompiler.compile("""
        import scroll
        state rows = range(200)
        ScrollView { List(spacing: 0) { for r in rows key r { Rect().frame(height: 40).fillWidth().id("r-\\(r)") } } }.id("s")
        on reveal(id) { scroll.reveal(id, 16, false) }
        on add(n) { rows.append(n); scroll.reveal("r-\\(n)", 16, false) }
        """), frame: NSRect(x: 0, y: 0, width: 200, height: 300), trust: .app)
        view.updateNow()
        let scroll = try XCTUnwrap(view.element(id: "s"))
        scroll.contentInsetTop = 50
        scroll.contentInsetBottom = 60
        return (view, scroll)
    }

    private func reveal(_ view: LoomView, _ id: String) {
        XCTAssertTrue(view.runtime.handle("reveal", [.string(id)]))
        view.updateNow()
    }

    func testAHiddenRowStartsTheGapUnderTheTopInset() throws {
        let (view, scroll) = try stage()
        for row in [100, 3, 140, 60] {
            reveal(view, "r-\(row)")
            let offset = try XCTUnwrap(view.contentOffset(of: "r-\(row)", in: scroll))
            XCTAssertEqual(scroll.scrollOffset.y, max(0, offset - 50 - 16), accuracy: 0.01, "row \(row)")
        }
        reveal(view, "r-0")
        XCTAssertEqual(scroll.scrollOffset.y, 0)
    }

    func testARowShownBetweenTheInsetsStaysAndOneBehindAnInsetMoves() throws {
        let (view, scroll) = try stage()
        func start() -> (whole: [Int], top: Int?, bottom: Int?) {
            view.scroll(scroll, toOffset: 405, animated: false)
            view.updateNow()
            let viewport = view.absoluteFrame(scroll), low = viewport.minY + 50, high = viewport.maxY - 60
            let frames = (0 ..< 200).compactMap { i in view.element(id: "r-\(i)").map { (i, view.absoluteFrame($0)) } }
            return (frames.filter { $0.1.minY >= low && $0.1.maxY <= high }.map(\.0), frames.first { $0.1.minY < low && $0.1.maxY > low }?.0, frames.first { $0.1.minY < high && $0.1.maxY > high }?.0)
        }
        let rows = start()
        XCTAssertGreaterThan(rows.whole.count, 1)
        for row in rows.whole {
            reveal(view, "r-\(row)")
            XCTAssertEqual(scroll.scrollOffset.y, 405, "row \(row) shows whole")
        }
        for row in [try XCTUnwrap(rows.top), try XCTUnwrap(rows.bottom)] {
            _ = start()
            reveal(view, "r-\(row)")
            let offset = try XCTUnwrap(view.contentOffset(of: "r-\(row)", in: scroll))
            XCTAssertNotEqual(scroll.scrollOffset.y, 405, "row \(row) is partly behind an inset")
            XCTAssertEqual(scroll.scrollOffset.y, offset - 66, accuracy: 0.01)
        }
    }

    func testARowTheSameHandlerAddsIsRevealed() throws {
        let (view, scroll) = try stage()
        XCTAssertTrue(view.runtime.handle("add", [.int(900)]))
        view.updateNow()
        XCTAssertNotNil(view.element(id: "r-900"))
        XCTAssertEqual(scroll.scrollOffset.y, scroll.maxScrollOffset, accuracy: 0.01)
        XCTAssertGreaterThan(scroll.scrollOffset.y, 7000)
        reveal(view, "missing")
        XCTAssertEqual(scroll.scrollOffset.y, scroll.maxScrollOffset, accuracy: 0.01)
    }
}
