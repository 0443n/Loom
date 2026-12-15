import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class LayoutWorkCountTests: XCTestCase {
    struct Work: Equatable, CustomStringConvertible {
        var measured = 0
        var texts = 0
        var placed = 0
        var arranged = 0
        var realized = 0

        var description: String { "measured \(measured), texts \(texts), placed \(placed), arranged \(arranged), realized \(realized)" }
    }

    final class Page {
        let runtime: LoomRuntime
        let measurer = RelayoutFuzzTests.Measurer()
        let engine: LayoutEngine
        var size: CGSize
        var realized = 0

        init(_ source: String, size: CGSize, state: [String: Value] = [:]) throws {
            runtime = LoomRuntime(document: try LoomCompiler.compile(source), initialState: state, trust: .app)
            engine = LayoutEngine(measurer: measurer)
            self.size = size
            layout()
        }

        var scroll: Element? {
            var found: Element?
            func walk(_ e: Element) {
                if found == nil, e.kind == .scroll { found = e }
                for c in e.children where found == nil { walk(c) }
            }
            walk(runtime.root)
            return found
        }

        func layout() {
            _ = runtime.flush()
            engine.layout(runtime.root, in: size)
            for _ in 0..<16 {
                guard realizeWindow() else { break }
                _ = runtime.flush()
                engine.layout(runtime.root, in: size)
            }
        }

        func realizeWindow() -> Bool {
            var changed = false
            for fe in runtime.lazyForEaches {
                guard let list = fe.layoutParent, fe.rowCount > 0, fe.rowOffsets.count == fe.rowCount else { continue }
                var offset = list.style.padding.top
                var node = list
                var scroller: Element?
                while let parent = node.layoutParent {
                    offset += node.frame.minY
                    if parent.kind == .scroll { scroller = parent; break }
                    node = parent
                }
                let viewport = scroller?.frame.height ?? size.height
                let top = (scroller?.scrollOffset.y ?? 0) - offset
                if fe.lazyRows?.contains(where: { $0 != nil }) != true {
                    if runtime.realize(fe, row: 0) != nil { changed = true; realized += 1 }
                    continue
                }
                let offsets = fe.rowOffsets
                var a = 0, b = offsets.count
                while a < b {
                    let m = (a + b) / 2
                    if m + 1 < offsets.count && offsets[m + 1] < top - viewport { a = m + 1 } else { b = m }
                }
                var i = a
                while i < offsets.count, offsets[i] <= top + 2 * viewport {
                    if i + 1 == offsets.count || offsets[i + 1] >= top - viewport, fe.lazyRows?[i] == nil, runtime.realize(fe, row: i) != nil {
                        changed = true
                        realized += 1
                    }
                    i += 1
                }
            }
            return changed
        }

        var counts: Work {
            Work(measured: engine.measureCount, texts: measurer.calls, placed: engine.placeCount, arranged: engine.arrangeCount, realized: realized)
        }

        func work(_ event: () -> Void) -> Work {
            let before = counts
            event()
            layout()
            let after = counts
            return Work(measured: after.measured - before.measured, texts: after.texts - before.texts, placed: after.placed - before.placed, arranged: after.arranged - before.arranged, realized: after.realized - before.realized)
        }

        func work(_ events: [() -> Void]) -> Work {
            var total = Work()
            for event in events {
                let w = work(event)
                total.measured += w.measured
                total.texts += w.texts
                total.placed += w.placed
                total.arranged += w.arranged
                total.realized += w.realized
            }
            return total
        }
    }

    static let chatRow = """
    HStack(spacing: 10) {
        ZStack {
            Circle().frame(width: 54, height: 54)
            Text(c.initials).fontSize(20)
        }
        VStack(spacing: 2, align: .leading) {
            HStack {
                Text(c.name).lineLimit(1)
                Spacer()
                Text(c.time)
            }
            HStack {
                Text(c.text).lineLimit(2)
                Spacer()
                if c.unread > 0 { Text(str(c.unread)).fontSize(12).padding(horizontal: 6, vertical: 2) }
            }
        }
    }
    .padding(horizontal: 10, vertical: 6)
    """

    static func chats(_ n: Int, from: Int = 0) -> Value {
        .list((from..<(from + n)).map { i in
            .record([
                "id": .int(i),
                "initials": .string(i % 2 == 0 ? "AB" : "C"),
                "name": .string(["Anna Ivanova", "Boris Lopez", "Carla Chen", "Dmitri Ivanova"][i % 4]),
                "time": .string(i % 5 == 0 ? "now" : "12:\(10 + i % 50)"),
                "text": .string(i % 5 == 0 ? "Photo" : "See you at \(i % 12 + 1) tomorrow, and bring the \(i % 4 == 0 ? "slides" : "notes") please"),
                "unread": .int(i % 9 == 0 ? 0 : i % 4 * 3),
            ])
        })
    }

    static let built = "state chats = []\nScrollView {\n    VStack {\n        for c in chats key c.id {\n" + chatRow + "\n        }\n    }\n}"
    static let listed = "state chats = []\nList {\n    for c in chats key c.id {\n" + chatRow + "\n    }\n}"

    static let widths: [CGFloat] = (0..<40).map { CGFloat(300 + ($0 * 37) % 390) }

    func resizes(_ page: Page) -> [() -> Void] {
        LayoutWorkCountTests.widths.map { w in { page.size.width = w } }
    }

    func testBuiltStackResizeWork() throws {
        let page = try Page(LayoutWorkCountTests.built, size: CGSize(width: 400, height: 800), state: ["chats": LayoutWorkCountTests.chats(300)])
        XCTAssertEqual(page.work(resizes(page)), Work(measured: 68486, texts: 8258, placed: 44761, arranged: 29979, realized: 0))
    }

    func testBuiltStackLiveResizeWork() throws {
        let page = try Page(LayoutWorkCountTests.built, size: CGSize(width: 400, height: 800), state: ["chats": LayoutWorkCountTests.chats(300)])
        page.engine.visibleResizeOnly = true
        let drag = page.work(resizes(page))
        page.engine.visibleResizeOnly = false
        let end = page.work { _ = page.engine.takeDeferredResize() }
        XCTAssertEqual(drag, Work(measured: 3464, texts: 404, placed: 2286, arranged: 1556, realized: 0))
        XCTAssertEqual(end, Work(measured: 6802, texts: 2800, placed: 3802, arranged: 2402, realized: 0))
    }

    func testListResizeWork() throws {
        let page = try Page(LayoutWorkCountTests.listed, size: CGSize(width: 400, height: 800), state: ["chats": LayoutWorkCountTests.chats(1000)])
        XCTAssertEqual(page.work(resizes(page)), Work(measured: 7858, texts: 685, placed: 5473, arranged: 3110, realized: 0))
    }

    static let reorder = """
    state rows = range(0, 300)
    state round = 0
    on shuffle() {
        round += 1
        rows = sortBy(rows, r => (r * 7919 + round * 104729) % 1000)
    }
    List {
        for r in rows key r {
            HStack {
                Text("Row \\(r)")
                Spacer()
                Text(str(r % 60))
            }
            .padding(horizontal: 10, vertical: 6)
        }
    }
    """

    func testListReorderWork() throws {
        let page = try Page(LayoutWorkCountTests.reorder, size: CGSize(width: 400, height: 800))
        let events = (0..<10).map { _ in { _ = page.runtime.handle("shuffle") } }
        XCTAssertEqual(page.work(events), Work(measured: 1232, texts: 972, placed: 3155, arranged: 503, realized: 243))
    }

    static let typing = """
    state query = ""
    state people = map(range(300), i => [id: i, name: ["Anna", "Boris", "Carla", "Dmitri", "Elena", "Farid", "Gita"][i % 7] + " " + ["Ivanova", "Lopez", "Chen"][i % 3] + " \\(i)", online: i % 2 == 1])
    VStack {
        let found = filter(people, p => query == "" || contains(lower(p.name), lower(query)))
        Text("\\(count(found)) found")
        for p in found key p.id {
            HStack {
                Text(p.name)
                if p.online { Text("online") }
            }
        }
    }
    """

    func testTypingWork() throws {
        let page = try Page(LayoutWorkCountTests.typing, size: CGSize(width: 400, height: 800))
        let queries = ["c", "ch", "che", "chen", "chen 1", "chen 12", "chen 1", "chen", "e", "el", "ele", ""]
        let events = queries.map { q in { page.runtime.set("query", .string(q)) } }
        XCTAssertEqual(page.work(events), Work(measured: 1189, texts: 1424, placed: 1681, arranged: 477, realized: 0))
    }

    static let interrupted = """
    state open = false
    on toggle() { open = !open }
    VStack(align: .leading) {
        VStack(spacing: 4) {
            for i in range(0, 20) {
                Text("Item \\(i)").frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .frame(width: open ? 360 : 120, height: open ? 600 : 200)
    }
    """

    func testInterruptedToggleWork() throws {
        let page = try Page(LayoutWorkCountTests.interrupted, size: CGSize(width: 400, height: 800))
        let events = (0..<20).map { _ in { _ = page.runtime.handle("toggle") } }
        XCTAssertEqual(page.work(events), Work(measured: 60, texts: 400, placed: 440, arranged: 40, realized: 0))
    }

    static let feed = """
    state items = []
    ScrollView {
        VStack(spacing: 0) {
            Text("Header")
            List(spacing: 2) {
                for item in items key item.id {
                    HStack {
                        Text(item.name).lineLimit(1)
                        Spacer()
                        Text(item.body).lineLimit(item.lines)
                    }
                    .padding(horizontal: 10, vertical: 6)
                }
            }
        }
    }
    """

    static func items(_ n: Int, taller: Int = -1, first: Int = 0) -> Value {
        .list((first..<n).map { i in
            .record(["id": .int(i), "name": .string("Item \(i)"), "body": .string(i == taller ? "a much longer body that wraps over a few lines in the row" : "short body \(i % 13)"), "lines": .int(i == taller ? 0 : 1)])
        })
    }

    func lazyListWork(rows: Int) throws -> [Work] {
        let page = try Page(LayoutWorkCountTests.feed, size: CGSize(width: 320, height: 600), state: ["items": LayoutWorkCountTests.items(rows)])
        guard let scroll = page.scroll else { throw XCTSkip("no scroll") }
        var work: [Work] = []
        work.append(page.work { scroll.scrollOffset.y = 1200 })
        work.append(page.work { scroll.scrollOffset.y += 300 })
        work.append(page.work { scroll.scrollOffset.y -= 450 })
        var inserted = LayoutWorkCountTests.items(rows)
        if case .list(var list) = inserted {
            list.insert(.record(["id": .int(-1), "name": .string("New"), "body": .string("new body"), "lines": .int(1)]), at: 0)
            inserted = .list(list)
        }
        work.append(page.work { page.runtime.set("items", inserted) })
        let visible = Int(scroll.scrollOffset.y / 30) + 5
        var taller = LayoutWorkCountTests.items(rows, taller: visible)
        if case .list(var list) = taller {
            list.insert(.record(["id": .int(-1), "name": .string("New"), "body": .string("new body"), "lines": .int(1)]), at: 0)
            taller = .list(list)
        }
        work.append(page.work { page.runtime.set("items", taller) })
        return work
    }

    func testALazyListCostsTheSameAtAHundredAndAHundredThousandRows() throws {
        let small = try lazyListWork(rows: 100)
        let large = try lazyListWork(rows: 100_000)
        XCTAssertEqual(small, large)
        XCTAssertEqual(small, [Work(measured: 193, texts: 152, placed: 156, arranged: 79, realized: 38), Work(measured: 53, texts: 40, placed: 44, arranged: 23, realized: 10), Work(measured: 0, texts: 0, placed: 1, arranged: 0, realized: 0), Work(measured: 3, texts: 0, placed: 90, arranged: 3, realized: 0), Work(measured: 8, texts: 3, placed: 53, arranged: 5, realized: 0)])
    }
}

