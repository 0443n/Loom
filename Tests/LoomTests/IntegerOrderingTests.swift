import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class IntegerOrderingTests: XCTestCase {
    func testSortByKeepsSourceOrderForTiesAcrossProjectionEdits() throws {
        let doc = try LoomCompiler.compile("""
        state rows = []
        ScrollView { List { for row in sortBy(rows, r => r.rank) key row.id { Text(row.id) } } }
        """)
        let sort = Expr(code: [.slot(0), .each(.sortBy, 0, 0)])
        let key = Expr(code: [.local(0), .field("rank")])
        let large = 1 << 53
        let cases: [[Value]] = [
            [.int(.max), .int(.min), 0, .int(.max), -1, .int(.min)],
            ["é", "z", "e\u{301}", "a", "z", "é"],
            [.int(large + 1), .double(Double(large)), .int(large), .double(-0.5), .int(large + 1)]
        ]
        for ranks in cases {
            func row(_ i: Int) -> Value {
                .record(["id": .int(i), "rank": ranks[i]])
            }
            var indices = Array(ranks.indices.dropLast())
            let runtime = LoomRuntime(document: doc, initialState: ["rows": .list(indices.map(row))], trust: .app)
            _ = runtime.flush()
            let list = try XCTUnwrap(runtime.lazyForEaches.first)
            func verify() {
                let expected = indices.sorted { (VM.compare(ranks[$0], ranks[$1]) ?? 0) < 0 }.map(row)
                let result = VM.eval(sort, slots: [.list(indices.map(row))], locals: [], env: nil, program: [key])
                XCTAssertEqual(result, .list(expected))
                let projected = runtime.rowTextSources(list, range: 0..<list.rowCount)?.rows.map { $0[$0.count - 2] }
                XCTAssertEqual(projected, expected)
            }
            let last = indices.count
            XCTAssertTrue(runtime.applyListOps("rows", [.insert(at: last, record: row(last))]))
            indices.append(last)
            _ = runtime.flush()
            verify()
            XCTAssertTrue(runtime.applyListOps("rows", [.move(key: .int(last), to: 0, from: last)]))
            indices.insert(indices.removeLast(), at: 0)
            _ = runtime.flush()
            verify()
        }
    }

    func testOrderingAndSelectionOfLargeIdentifiers() throws {
        let doc = try LoomCompiler.compile("""
        state output = nil
        on run(ids, rows) {
            output = [sort(ids), sortBy(rows, r => r.id), minBy(rows, r => r.id), maxBy(rows, r => r.id)]
        }
        Text("")
        """)
        let runtime = LoomRuntime(document: doc, trust: .app)
        let lo = Value.int(9_007_199_254_740_992)
        let hi = Value.int(9_007_199_254_740_993)
        let loRow = Value.record(["id": lo, "name": .string("earlier")])
        let hiRow = Value.record(["id": hi, "name": .string("later")])
        let args: [Value] = [.list([.int(.max), .int(Int.max - 1), hi, lo, .double(9_007_199_254_740_991)]), .list([hiRow, loRow])]
        XCTAssertTrue(runtime.handle("run", args))
        XCTAssertEqual(runtime.value(of: "output"), .list([
            .list([.double(9_007_199_254_740_991), lo, hi, .int(Int.max - 1), .int(.max)]),
            .list([loRow, hiRow]), loRow, hiRow
        ]))
    }

    func testRuntimeAndKernelAgreeOnMixedNumericOrdering() throws {
        let doc = try LoomCompiler.compile("""
        state output = nil
        on run(low, high) {
            output = [low < high, low <= high, low > high, low >= high, low == high, low != high,
                      min(high, low), max(low, high)]
        }
        Text("")
        """)
        let runtime = LoomRuntime(document: doc, trust: .app)
        let handler = try XCTUnwrap(doc.handlers.first(where: { $0.name == "run" }))
        guard case let .set(_, index)? = doc.actions[Int(handler.action)].ops.first else { return XCTFail("Expected a state assignment") }
        let kernel = try XCTUnwrap(Kernel.build(Int(index), doc.exprs))
        let large = 9_007_199_254_740_992
        let pairs: [(Value, Value)] = [
            (.int(large), .int(large + 1)),
            (.double(Double(large)), .int(large + 1)),
            (.int(-large - 1), .double(Double(-large))),
            (.int(.max), .double(Double(Int.max))),
            (.int(.min), .int(Int.min + 1)),
            (.int(-2), .double(-1.5)),
            (.double(1.5), .int(2)),
        ]
        for (low, high) in pairs {
            let response = Value.list([.bool(true), .bool(true), .bool(false), .bool(false), .bool(false), .bool(true), low, high])
            let args = [low, high]
            XCTAssertTrue(runtime.handle("run", args))
            XCTAssertEqual(runtime.value(of: "output"), response)
            var steps = 0
            XCTAssertEqual(kernel.run(runtime.slots, ValueBuffer(args), nil, doc.exprs, &steps), response)
        }
    }

    func testWarmedRuntimeKeepsItsIntegerComparisonsExact() throws {
        let doc = try LoomCompiler.compile("""
        state output = nil
        on run(low, high) {
            output = low < high && high > low && !(low >= high) && !(high <= low)
        }
        Text("")
        """)
        let runtime = LoomRuntime(document: doc, trust: .app)
        for i in 0..<320 {
            XCTAssertTrue(runtime.handle("run", [.int(i), .int(i + 1)]))
        }
        XCTAssertEqual(runtime.value(of: "output"), .bool(true))
        let values = [Int.min, -(1 << 53) - 1, 1 << 53, Int.max - 1]
        for low in values {
            XCTAssertTrue(runtime.handle("run", [.int(low), .int(low + 1)]))
            XCTAssertEqual(runtime.value(of: "output"), .bool(true), "pair starting at \(low)")
        }
    }
}
