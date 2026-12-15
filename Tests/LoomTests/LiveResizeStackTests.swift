import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class LiveResizeStackTests: XCTestCase {
    typealias Fuzz = RelayoutFuzzTests

    static let page = """
    state rows = []
    state wide = false
    ScrollView {
        VStack(spacing: 4) {
            Text("Header that wraps when the window gets narrow enough").padding(8)
            for r in rows key r.id {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().frame(width: 40, height: 40)
                        Text(r.initials)
                    }
                    VStack(spacing: 2, align: .leading) {
                        HStack {
                            Text(r.name).lineLimit(1)
                            Spacer()
                            Text(r.time)
                        }
                        Text(r.body).lineLimit(wide ? 0 : 2)
                    }
                }
                .padding(h: 10, v: 6)
                .margin(r.id % 5 == 0 ? 2 : 0)
            }
        }
    }
    """

    static func rows(_ n: Int) -> Value {
        .list((0..<n).map { i in
            let body = i % 3 == 0 ? "Photo" : "See you at \(i % 12 + 1) tomorrow and bring the \(i % 4 == 0 ? "slides from the long meeting" : "notes") please"
            return .record(["id": .int(i), "initials": .string(i % 2 == 0 ? "AB" : "C"), "name": .string(i % 7 == 0 ? "Dmitri Ivanova" : "Anna Lopez"), "time": .string(i % 5 == 0 ? "now" : "12:\(10 + i % 50)"), "body": .string(body)])
        })
    }

    struct Page {
        let runtime: LoomRuntime
        let engine = LayoutEngine(measurer: Fuzz.Measurer())

        init(rows: Int) throws {
            let document = try LoomCompiler.compile(LiveResizeStackTests.page)
            runtime = LoomRuntime(document: document, initialState: ["rows": LiveResizeStackTests.rows(rows)])
        }

        var scroll: Element {
            var found: Element?
            func walk(_ e: Element) { if e.kind == .scroll, found == nil { found = e }; e.children.forEach(walk) }
            walk(runtime.root)
            return found!
        }

        func layout(_ size: CGSize) {
            _ = runtime.flush()
            engine.layout(runtime.root, in: size)
            Fuzz.settle(runtime.root)
        }

        func shot() -> Fuzz.Shot {
            var out = Fuzz.Shot()
            Fuzz.shot(runtime.root, &out)
            return out
        }
    }

    static let widths: [CGFloat] = [320, 301, 287.5, 260, 333, 410, 520, 515, 290, 240, 377, 460]

    func testVisibleOnlyResizeOfAStackPageEndsLikeAFullLayout() throws {
        let live = try Page(rows: 300)
        let full = try Page(rows: 300)
        let height: CGFloat = 600
        live.layout(CGSize(width: 360, height: height))
        full.layout(CGSize(width: 360, height: height))
        let measures = (live: live.engine.measureCount, full: full.engine.measureCount)
        live.engine.visibleResizeOnly = true
        for w in LiveResizeStackTests.widths {
            live.layout(CGSize(width: w, height: height))
            full.layout(CGSize(width: w, height: height))
        }
        XCTAssertTrue(live.engine.hasDeferredResize)
        XCTAssertLessThan((live.engine.measureCount - measures.live) * 5, full.engine.measureCount - measures.full)
        live.engine.visibleResizeOnly = false
        XCTAssertTrue(live.engine.takeDeferredResize())
        live.layout(CGSize(width: LiveResizeStackTests.widths.last!, height: height))
        XCTAssertEqual(live.shot(), full.shot())
        XCTAssertEqual(live.scroll.scrollOffset, full.scroll.scrollOffset)
    }

    func testEndOfLiveResizeKeepsTheFirstVisibleRowInPlace() throws {
        let live = try Page(rows: 300)
        let full = try Page(rows: 300)
        let height: CGFloat = 600
        live.layout(CGSize(width: 360, height: height))
        full.layout(CGSize(width: 360, height: height))
        live.scroll.scrollOffset.y = 4321
        full.scroll.scrollOffset.y = 4321
        live.engine.visibleResizeOnly = true
        for w in LiveResizeStackTests.widths {
            live.layout(CGSize(width: w, height: height))
            full.layout(CGSize(width: w, height: height))
        }
        let offset = live.scroll.scrollOffset.y
        let column = live.scroll.layoutChildren[0]
        guard let row = column.layoutChildren.first(where: { !$0.needsLayout && $0.frame.maxY > offset }) else { return XCTFail("no visible row") }
        let screenY = row.frame.minY - offset
        live.engine.visibleResizeOnly = false
        XCTAssertTrue(live.engine.takeDeferredResize())
        live.layout(CGSize(width: LiveResizeStackTests.widths.last!, height: height))
        XCTAssertEqual(live.shot(), full.shot())
        XCTAssertEqual(row.frame.minY - live.scroll.scrollOffset.y, screenY)
        XCTAssertNotEqual(live.scroll.scrollOffset.y, offset)
    }
}
