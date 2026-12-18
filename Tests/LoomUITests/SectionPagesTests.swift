import AppKit
import XCTest
@testable import LoomUI

final class SectionPagesTests: XCTestCase {
    private let frame = NSRect(x: 0, y: 0, width: 400, height: 300)

    private func content() -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        view.wantsLayer = true
        return view
    }

    func testHostedPagesPlaceTheirContentAndOnlyTheSelectedOneTakesInput() throws {
        let sections = LoomSectionView(frame: frame, count: 3, selected: 1)
        let selected = content()
        let neighbor = content()
        sections.setContent(selected, at: 1)
        sections.setContent(neighbor, at: 0)
        XCTAssertTrue(sections.content(at: 1) === selected)
        XCTAssertTrue(sections.content(at: 0) === neighbor)
        XCTAssertNil(sections.content(at: 2))
        XCTAssertNil(sections.content(at: 3))
        XCTAssertEqual(selected.frame, NSRect(origin: .zero, size: frame.size))
        XCTAssertTrue(sections.pages[1].isFlipped)
        let point = NSPoint(x: 20, y: 20)
        XCTAssertTrue(sections.pages[1].hitTest(point) === selected)
        XCTAssertNil(sections.pages[0].hitTest(point))
        XCTAssertEqual(sections.pages[0].accessibilityChildren()?.count, 0)
        sections.setContent(nil, at: 0)
        XCTAssertNil(sections.content(at: 0))
        XCTAssertNil(neighbor.superview)
    }

    func testSettlingAwayDetachesThePageAndReportsIt() throws {
        let sections = LoomSectionView(frame: frame, count: 2, selected: 0)
        sections.setContent(content(), at: 0)
        var detached: [Int] = []
        sections.onPageDetach = { detached.append($0) }
        XCTAssertTrue(sections.isAttached(0))
        XCTAssertFalse(sections.isAttached(1))
        sections.select(1, animated: false)
        XCTAssertEqual(sections.selectedIndex, 1)
        XCTAssertTrue(sections.isAttached(1))
        XCTAssertFalse(sections.isAttached(0))
        XCTAssertEqual(detached, [0])
        XCTAssertNil(sections.pages[0].superview)
        XCTAssertNotNil(sections.content(at: 0))
    }
}
