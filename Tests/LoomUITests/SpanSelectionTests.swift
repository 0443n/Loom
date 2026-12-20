import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class SpanSelectionTests: XCTestCase {
    private let runs: Value = .list([
        .record(["text": .string("🐈 Read "), "weight": .string("bold")]),
        .record(["text": .string("more about wrapped links"), "link": .string("article")])
    ])

    func testSelectionPreservesAndRebasesPartialRuns() throws {
        let rich = LoomSpans.parse(runs)
        let selected = try XCTUnwrap(rich.slice(NSRange(location: 3, length: 9)))
        XCTAssertEqual(selected.string, "Read more")
        XCTAssertEqual(selected.runs.map(\.range), [NSRange(location: 0, length: 5), NSRange(location: 5, length: 4)])
        XCTAssertEqual(selected.runs.first?.weight, "bold")
        XCTAssertEqual(selected.links.first?.target, "article")
        XCTAssertEqual(rich.slice(NSRange(location: 0, length: 2))?.string, "🐈")
        XCTAssertNil(rich.slice(NSRange(location: 0, length: 1)))
        XCTAssertNil(rich.slice(NSRange(location: 1, length: 1)))
        XCTAssertNil(rich.slice(NSRange(location: NSNotFound, length: 1)))
        XCTAssertNil(rich.slice(NSRange(location: 1, length: Int.max)))
    }

    func testQuoteHeaderAndWrappedLinkInHostedSelection() throws {
        var rich = LoomSpans.parse(runs)
        var quote = LoomQuote(id: "1", color: .token("accent"))
        quote.header = "Reference"
        quote.link = "header"
        for i in rich.runs.indices { rich.runs[i].quote = quote }
        let registry = LoomHostText()
        let publication = try XCTUnwrap(registry.publish("quote", spans: .spans(LoomParsedSpans(rich)), font: FontSpec(size: 13), theme: .light, maxWidth: 122))
        let document = try LoomCompiler.compile("""
        state body = []
        Text(spans: body).font(size: 13).selectable().id("body")
        """)
        let view = LoomView(document: document, initialState: ["body": publication.spans], frame: CGRect(origin: .zero, size: publication.size), trust: .app, hostTextRegistry: registry)
        view.updateNow()
        let element = try XCTUnwrap(view.element(id: "body"))
        let box = try XCTUnwrap(view.textBox(element))
        XCTAssertEqual(box.quotes.count, 1)
        let header = try XCTUnwrap(box.quotes.first?.headerFrame)
        let origin = view.rect(of: element).origin
        let headerPoint = CGPoint(x: header.midX + origin.x, y: header.midY + origin.y)
        XCTAssertEqual(view.textLink(at: headerPoint)?.target, "header")
        XCTAssertEqual(view.textLink(at: headerPoint)?.frame, header.offsetBy(dx: origin.x, dy: origin.y))
        view.nativeParagraphText = LoomCoreTextBackend.Label(rich.string, font: .systemFont(ofSize: 13))
        XCTAssertEqual(view.nativeParagraphLink(at: headerPoint)?.target, "header")
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: headerPoint, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        var menu: LoomTextMenu?
        view.textMenu = { _, request in menu = request }
        XCTAssertTrue(view.openContextMenu(event, at: headerPoint))
        XCTAssertEqual(menu?.link, "header")
        XCTAssertEqual(menu?.linkText, "Reference")
        XCTAssertEqual(menu?.text, "Reference")
        XCTAssertNil(menu?.selectionRange)
        XCTAssertNil(view.selectedText)
        let fragments = box.rects(for: box.links.map(\.range))
        XCTAssertGreaterThan(fragments.count, 1)
        for fragment in fragments where fragment.width > 0 {
            let point = CGPoint(x: fragment.midX + origin.x, y: fragment.midY + origin.y)
            let hit = try XCTUnwrap(view.textLink(at: point))
            XCTAssertEqual(hit.target, "article")
            XCTAssertTrue(hit.frame.contains(point))
            XCTAssertEqual(view.nativeParagraphLink(at: point)?.frame, hit.frame)
        }
        let range = NSRange(location: 3, length: 9)
        view.setTextSelection(element, range)
        XCTAssertEqual(view.selectedSpans, rich.slice(range))
        XCTAssertEqual(view.selectedSpans?.quotes.first?.range, NSRange(location: 0, length: 9))
        view.permitsTextSelection = { false }
        XCTAssertNil(view.selectedSpans)
    }
}
