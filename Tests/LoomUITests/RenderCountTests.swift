import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class RenderCountTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        closeWindows()
        LoomCaches.purge()
        super.tearDown()
    }

    private func closeWindows() {
        windows.forEach { $0.contentView = nil; $0.close() }
        windows = []
    }

    private static func list(boxed: Bool) -> String {
        """
        state rows = []
        ScrollView {
            List(spacing: 0) {
                for row in rows key row.id {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Circle().fill("#3390EC").frame(width: 36, height: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 0) {
                                    Text(row.title).font(size: 14).lineLimit(1)
                                    Spacer()
                                    Text(row.date).font(size: 12).color("secondary").lineLimit(1)
                                }
                                HStack(spacing: 4) {
                                    Text(row.preview).font(size: 13).color("secondary").lineLimit(1)
                                    Spacer()
                                    if row.badge != "" {
                                        HStack { Text(row.badge).font(size: 11).padding(h: 5) }.frame(minWidth: 20, height: 20).background("#3390EC").cornerRadius(10)
                                    }
                                }
                            }
                        }.padding(h: 8, v: 6)
                    }\(boxed ? ".background(\"#F4F4F4\")" : "")
                }
            }
        }
        """
    }

    private struct Row {
        var id: Int
        var title: String
        var badge: String

        var value: Value {
            .record(["id": .int(id), "title": .string(title), "date": .string("9:\(10 + id % 50)"), "preview": .string("Message number \(id) in this chat"), "badge": .string(badge)])
        }
    }

    private static func rows(_ count: Int) -> [Row] {
        (0 ..< count).map { Row(id: $0, title: "Chat \($0)", badge: $0 % 3 == 0 ? "" : "\($0 % 9 + 1)") }
    }

    @MainActor private func host(boxed: Bool, flat: Bool, rtl: Bool = false, rows: [Row]) throws -> LoomView {
        let document = try LoomCompiler.compile(RenderCountTests.list(boxed: boxed), trust: .app)
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: 320, height: 480), trust: .app, rendersInitially: false)
        view.textSystem.sharedBoxes = nil
        if !flat { view.preferLayerBackedListRendering() }
        if rtl { view.userInterfaceLayoutDirection = .rightToLeft }
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        view.runtime.set("rows", .list(rows.map(\.value)))
        view.updateNow()
        return view
    }

    private struct Delta: Equatable, CustomStringConvertible {
        var walked = 0, painted = 0, moved = 0, flatPainted = 0, liveText = 0

        init(_ a: LoomRenderCounters, _ b: LoomRenderCounters) {
            walked = b.walked - a.walked
            painted = b.painted - a.painted + b.motionPainted - a.motionPainted
            moved = b.moved - a.moved
            flatPainted = b.flatPainted - a.flatPainted
            liveText = b.liveTextDrawn - a.liveTextDrawn
        }

        var description: String {
            "walked \(walked) painted \(painted) moved \(moved) flatPainted \(flatPainted) liveText \(liveText)"
        }
    }

    private enum Step: CustomStringConvertible {
        case badge(row: Int, to: String)
        case title(row: Int, to: String)
        case insertAbove(id: Int)
        case removeFirst
        case moveToTop(row: Int)
        case scroll(CGFloat)
        case width(CGFloat)

        var description: String {
            switch self {
            case let .badge(row, to): return "badge \(row) \(to)"
            case let .title(row, to): return "title \(row) \(to)"
            case let .insertAbove(id): return "insert \(id)"
            case .removeFirst: return "remove first"
            case let .moveToTop(row): return "move \(row) to top"
            case let .scroll(dy): return "scroll \(dy)"
            case let .width(w): return "width \(w)"
            }
        }
    }

    @MainActor private func apply(_ step: Step, _ view: LoomView, _ rows: inout [Row]) throws {
        switch step {
        case let .badge(row, to): rows[row].badge = to
        case let .title(row, to): rows[row].title = to
        case let .insertAbove(id): rows.insert(Row(id: id, title: "New \(id)", badge: "1"), at: 0)
        case .removeFirst: rows.removeFirst()
        case let .moveToTop(row): rows.insert(rows.remove(at: row), at: 0)
        case let .scroll(dy):
            view.scroll(try XCTUnwrap(view.firstScroll()), by: dy)
            return
        case let .width(w):
            try XCTUnwrap(view.window).setContentSize(NSSize(width: w, height: 480))
            return
        }
        view.runtime.set("rows", .list(rows.map(\.value)))
    }

    @MainActor private func measure(_ view: LoomView, _ rows: inout [Row], _ step: Step) throws -> Delta {
        let before = view.renderCounters
        try apply(step, view, &rows)
        view.updateNow()
        return Delta(before, view.renderCounters)
    }

    private static let steps: [Step] = [
        .badge(row: 4, to: "7"), .badge(row: 4, to: ""), .badge(row: 4, to: "12"), .title(row: 2, to: "A much longer chat title that truncates"),
        .insertAbove(id: 1000), .moveToTop(row: 6), .removeFirst, .scroll(37), .scroll(300), .moveToTop(row: 12), .scroll(-120), .width(300), .width(320),
    ]

    @MainActor private func counts(boxed: Bool, flat: Bool) throws -> [String] {
        var rows = RenderCountTests.rows(60)
        let view = try host(boxed: boxed, flat: flat, rows: rows)
        return try RenderCountTests.steps.map { try measure(view, &rows, $0).description }
    }

    @MainActor func testCountsPerEventInALayerBackedListWithRowLayers() throws {
        XCTAssertEqual(try counts(boxed: true, flat: false), [
            "walked 15 painted 1 moved 0 flatPainted 0 liveText 1",
            "walked 159 painted 1 moved 12 flatPainted 0 liveText 0",
            "walked 161 painted 3 moved 14 flatPainted 0 liveText 1",
            "walked 15 painted 1 moved 3 flatPainted 0 liveText 1",
            "walked 174 painted 7 moved 20 flatPainted 0 liveText 3",
            "walked 89 painted 0 moved 7 flatPainted 0 liveText 0",
            "walked 161 painted 0 moved 13 flatPainted 0 liveText 0",
            "walked 2 painted 0 moved 0 flatPainted 0 liveText 0",
            "walked 248 painted 45 moved 44 flatPainted 0 liveText 23",
            "walked 248 painted 0 moved 13 flatPainted 0 liveText 0",
            "walked 2 painted 0 moved 0 flatPainted 0 liveText 0",
            "walked 248 painted 22 moved 24 flatPainted 0 liveText 1",
            "walked 248 painted 22 moved 24 flatPainted 0 liveText 1",
        ])
    }

    @MainActor func testCountsPerEventInAFlatList() throws {
        XCTAssertEqual(try counts(boxed: true, flat: true), [
            "walked 3 painted 0 moved 0 flatPainted 1 liveText 0",
            "walked 15 painted 0 moved 9 flatPainted 1 liveText 0",
            "walked 15 painted 0 moved 9 flatPainted 1 liveText 0",
            "walked 3 painted 0 moved 0 flatPainted 1 liveText 0",
            "walked 16 painted 0 moved 14 flatPainted 1 liveText 0",
            "walked 9 painted 0 moved 7 flatPainted 0 liveText 0",
            "walked 15 painted 0 moved 13 flatPainted 0 liveText 0",
            "walked 2 painted 0 moved 0 flatPainted 0 liveText 0",
            "walked 22 painted 0 moved 7 flatPainted 7 liveText 0",
            "walked 22 painted 0 moved 13 flatPainted 0 liveText 0",
            "walked 2 painted 0 moved 0 flatPainted 0 liveText 0",
            "walked 22 painted 1 moved 21 flatPainted 20 liveText 0",
            "walked 22 painted 1 moved 21 flatPainted 20 liveText 0",
        ])
    }
}
