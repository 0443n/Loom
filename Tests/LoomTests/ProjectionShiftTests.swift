import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class ProjectionShiftTests: XCTestCase {
    func testReversedFilterPageKeepsHiddenRowCostsInSourceOrder() throws {
        func evaluate(_ item: Value) -> (Value, Int)? {
            guard case let .int(cost) = item else { return nil }
            return (.bool(cost.isMultiple(of: 2)), cost)
        }
        let source: [Value] = [.int(2), .int(4)]
        var projection = try XCTUnwrap(ListProjection(operation: .filter, source: source, overhead: VM.stepLimit - 18, evaluate: evaluate))
        let inserts = [7, 2, 3].map { ResolvedListOp.insert(at: 1, item: .int($0)) }
        let page = PendingListOpBatch(oldCount: 2, ops: inserts, structural: true, rekeyedLists: [])
        var evaluated = [Value]()
        let result = try XCTUnwrap(projection.apply(page, to: source, source: [2, 3, 2, 7, 4]) { item in
            evaluated.append(item)
            return evaluate(item)
        })
        XCTAssertEqual(evaluated, [.int(7), .int(2), .int(3)])
        XCTAssertEqual(result, [.int(2), .int(2), .int(4)])
        let removal = PendingListOpBatch(oldCount: 5, ops: [.remove(at: 1), .remove(at: 1)], structural: true, rekeyedLists: [])
        XCTAssertEqual(projection.apply(removal, to: result, source: [2, 7, 4], evaluate: evaluate), source)
        let overBudget = PendingListOpBatch(oldCount: 3, ops: [.insert(at: 0, item: .int(2)), .insert(at: 1, item: .int(4))],
                                            structural: true, rekeyedLists: [])
        XCTAssertNil(projection.apply(overBudget, to: source, source: [2, 4, 2, 7, 4], evaluate: evaluate))
    }

    func testSortedPagesPreserveTieOrderAndChargeInInputOrder() throws {
        let source = (0..<180).map(Value.int)
        let page = (180..<221).map(Value.int)
        func rank(_ item: Value) -> Int { item.asInt! % 9 }
        func evaluate(_ item: Value) -> (Value, Int)? {
            (.int(rank(item)), rank(item) + 1)
        }
        func ordered(_ rows: [Value]) -> [Value] {
            rows.sorted { rank($0) < rank($1) }
        }
        let allowance = (source + page).reduce(0) { $0 + rank($1) + 1 }
        for start in [0, 57, source.count] {
            for reverse in [false, true] {
                var projection = try XCTUnwrap(ListProjection(operation: .sortBy, source: source, overhead: VM.stepLimit - allowance, evaluate: evaluate))
                let inputs = reverse ? Array(page.reversed()) : page
                let inserts = inputs.enumerated().map { index, value in
                    ResolvedListOp.insert(at: reverse ? start : start + index, item: value)
                }
                let batch = PendingListOpBatch(oldCount: source.count, ops: inserts, structural: true, rekeyedLists: [])
                var seen: [Value] = []
                var expanded = source
                expanded.insert(contentsOf: page, at: start)
                let rows = try XCTUnwrap(projection.apply(batch, to: ordered(source), source: expanded) { item in
                    seen.append(item)
                    return evaluate(item)
                })
                XCTAssertEqual(seen, inputs)
                XCTAssertEqual(rows, ordered(expanded))
                let removals = page.indices.map { i in
                    ResolvedListOp.remove(at: reverse ? start + page.count - 1 - i : start)
                }
                let remove = PendingListOpBatch(oldCount: expanded.count, ops: removals, structural: true, rekeyedLists: [])
                XCTAssertEqual(projection.apply(remove, to: rows, source: source, evaluate: evaluate), ordered(source))
                XCTAssertEqual(projection.apply(batch, to: ordered(source), source: expanded, evaluate: evaluate), rows)
                let over = PendingListOpBatch(oldCount: expanded.count, ops: inserts, structural: true, rekeyedLists: [])
                XCTAssertNil(projection.apply(over, to: rows, source: expanded + page, evaluate: evaluate))
            }
        }
    }

    func testMovesAcrossVisibleAndHiddenRowsPreserveProjectedPositionsAndTieOrder() throws {
        for operation in [EachOp.filter, .sortBy] {
            func evaluate(_ item: Value) -> (Value, Int)? {
                let rank = item.asInt! % 3
                return (operation == .filter ? .bool(rank != 0) : .int(rank), rank + 1)
            }
            var source = (0..<13).map(Value.int)
            var projection = try XCTUnwrap(ListProjection(operation: operation, source: source, overhead: 2, evaluate: evaluate))
            var rows = projection.items(in: source)
            for from in source.indices {
                for to in source.indices {
                    let item = source.remove(at: from)
                    source.insert(item, at: to)
                    let move = ResolvedListOp.move(from: from, to: to, key: item)
                    let batch = PendingListOpBatch(oldCount: source.count, ops: [move], structural: true, rekeyedLists: [])
                    rows = try XCTUnwrap(projection.apply(batch, to: rows, source: source) { _ in
                        XCTFail("Moving a row should reuse its key")
                        return nil
                    })
                    let expected = operation == .filter
                        ? source.filter { $0.asInt! % 3 != 0 }
                        : source.sorted { $0.asInt! % 3 < $1.asInt! % 3 }
                    XCTAssertEqual(rows, expected)
                    XCTAssertEqual(projection.items(in: source), expected)
                }
            }
        }
    }

    func testMixedHostEditsKeepProjectedKeysInTheirExpectedOrder() throws {
        let source = ["filter(rows, r => r.visible)", "sortBy(rows, r => r.rank)"]
        for (index, expression) in source.enumerated() {
            let document = try LoomCompiler.compile("""
                state rows = []
                ScrollView { List { for row in \(expression) key row.id { Text(row.id) } } }
                """)
            func row(_ id: Int) -> Value {
                .record(["id": .int(id), "visible": .bool(id % 3 != 0), "rank": .int(id % 11)])
            }
            var records = (0..<800).map(row)
            let runtime = LoomRuntime(document: document, initialState: ["rows": .list(records)], trust: .app)
            _ = runtime.flush()
            var loop: Element?
            runtime.root.forEachDescendant { if $0.kind == .forEach { loop = $0 } }
            let list = try XCTUnwrap(loop)
            func verify() {
                let expected = index == 0 ? records.filter { item in
                    guard case let .record(record) = item else { return false }
                    return record["visible"]?.isTruthy == true
                } : records.sorted { lhs, rhs in
                    guard case let .record(left) = lhs, case let .record(right) = rhs else { return false }
                    return (left["rank"]?.asInt ?? 0) < (right["rank"]?.asInt ?? 0)
                }
                let projected = runtime.rowTextSources(list, range: 0..<list.rowCount)?.rows.map { $0[$0.count - 2] }
                XCTAssertEqual(projected, expected)
            }
            XCTAssertTrue(runtime.applyListOps("rows", [.insert(at: 800, record: row(801))]))
            records.append(row(801))
            _ = runtime.flush()
            verify()
            for reversed in [false, true] {
                let page = (900..<921).map(row)
                let inserts = page.indices.map { i in
                    LoomListOp.insert(at: reversed ? 20 : 20 + i, record: page[reversed ? page.count - 1 - i : i])
                }
                XCTAssertTrue(runtime.applyListOps("rows", inserts))
                records.insert(contentsOf: page, at: 20)
                _ = runtime.flush()
                verify()
                let removals = page.indices.map { i -> LoomListOp in
                    let offset = reversed ? page.count - 1 - i : i
                    return .remove(key: .int(900 + offset), at: reversed ? 20 + offset : 20)
                }
                XCTAssertTrue(runtime.applyListOps("rows", removals))
                records.removeSubrange(20..<(20 + page.count))
                _ = runtime.flush()
                verify()
            }
            let mixed: [LoomListOp] = [
                .remove(key: .int(801), at: 800), .insert(at: 786, record: row(802)),
                .move(key: .int(0), to: 600, from: 0), .move(key: .int(799), to: 2),
            ]
            XCTAssertTrue(runtime.applyListOps("rows", mixed))
            records.removeLast()
            records.insert(row(802), at: 786)
            records.insert(records.removeFirst(), at: 600)
            records.insert(records.removeLast(), at: 2)
            _ = runtime.flush()
            verify()
        }
    }
}
