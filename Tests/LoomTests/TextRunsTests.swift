import Foundation
import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class TextRunsTests: XCTestCase {
    private func runs(_ text: String, _ marks: Value, base: Value = .null) throws -> [Value] {
        let doc = try LoomCompiler.compile("state text = \"\"\nstate marks = []\nstate base = nil\nstate out = []\non run { out = base == nil ? textRuns(text, marks) : textRuns(text, marks, base) }\nText(\"\")")
        let runtime = LoomRuntime(document: doc, initialState: ["text": .string(text), "marks": marks, "base": base])
        _ = runtime.handle("run")
        return runtime.value(of: "out")?.asList ?? []
    }

    private func field(_ value: Value, _ key: String) -> Value? {
        guard case let .record(record) = value else { return nil }
        return record[key]
    }

    private func mark(_ offset: Int, _ length: Int, _ fields: [String: Value]) -> Value {
        var record = fields
        record["offset"] = .int(offset)
        record["length"] = .int(length)
        return .record(record)
    }

    func testSplitsAtUTF16BoundariesAndMergesOverlappingMarks() throws {
        let out = try runs("Hello 😀 bold world", .list([
            mark(9, 10, ["weight": .string("bold")]),
            mark(14, 5, ["italic": .bool(true), "link": .string("w")]),
        ]), base: .record(["color": .string("text")]))
        XCTAssertEqual(out.map { field($0, "text")?.asString }, ["Hello 😀 ", "bold ", "world"])
        XCTAssertEqual(field(out[0], "weight"), nil)
        XCTAssertEqual(field(out[0], "color")?.asString, "text")
        XCTAssertEqual(field(out[1], "weight")?.asString, "bold")
        XCTAssertNil(field(out[1], "italic"))
        XCTAssertEqual(field(out[2], "weight")?.asString, "bold")
        XCTAssertEqual(field(out[2], "italic"), .bool(true))
        XCTAssertEqual(field(out[2], "link")?.asString, "w")
        XCTAssertNil(field(out[2], "offset"))
        XCTAssertNil(field(out[2], "length"))
    }

    func testLaterMarksWinAndRangesClampToText() throws {
        let out = try runs("abcdef", .list([
            mark(0, 4, ["color": .string("link")]),
            mark(2, 100, ["color": .string("red")]),
            mark(-1, 3, ["weight": .string("bold")]),
            mark(3, 0, ["weight": .string("bold")]),
            .string("ignored"),
        ]))
        XCTAssertEqual(out.map { field($0, "text")?.asString }, ["ab", "cd", "ef"])
        XCTAssertEqual(out.map { field($0, "color")?.asString }, ["link", "red", "red"])
        XCTAssertTrue(out.allSatisfy { field($0, "weight") == nil })
    }

    func testBoundaryInsideSurrogatePairMovesToItsStart() throws {
        let out = try runs("a😀b", .list([mark(2, 2, ["mono": .bool(true)])]))
        XCTAssertEqual(out.map { field($0, "text")?.asString }, ["a", "😀b"])
        XCTAssertEqual(field(out[1], "mono"), .bool(true))
    }

    func testEmptyTextAndPlainText() throws {
        XCTAssertEqual(try runs("", .list([mark(0, 1, ["weight": .string("bold")])])), [])
        let plain = try runs("plain", .list([]))
        XCTAssertEqual(plain.map { field($0, "text")?.asString }, ["plain"])
    }

    func testRunCountIsCappedAndTheLastRunKeepsTheRest() throws {
        let text = String(repeating: "ab", count: 600)
        let marks = Value.list((0..<600).map { mark($0 * 2, 1, ["weight": .string("bold")]) })
        let out = try runs(text, marks)
        XCTAssertEqual(out.count, 512)
        XCTAssertEqual(out.compactMap { field($0, "text")?.asString }.joined(), text)
    }

    func testDisplayReplacementsPreserveSourceLinksAndIntersectingStyles() throws {
        let out = try runs("😀 @d 1:23 let x", .list([
            mark(11, 5, ["mono": .bool(true), "quote": .record(["id": .string("p"), "code": .bool(true), "header": .string("Swift")])]),
            mark(6, 4, ["replacement": .string("▶"), "link": .string("seek:6")]),
            mark(3, 2, ["replacement": .string("Dec 20"), "link": .string("date:3")]),
            mark(4, 2, ["italic": .bool(true)]),
            mark(3, 7, ["weight": .string("bold")])
        ]))
        let rich = LoomSpans.parse(.list(out))
        XCTAssertEqual(rich.string, "😀 Dec 20 ▶ let x")
        XCTAssertEqual(rich.runs.filter { $0.italic }.map(\.range), [NSRange(location: 3, length: 6), NSRange(location: 9, length: 1)])
        XCTAssertEqual(rich.runs.compactMap(\.link), ["date:3", "seek:6"])
        XCTAssertEqual(rich.runs.filter { $0.weight == "bold" }.map(\.length), [6, 1, 1])
        XCTAssertEqual(rich.runs.last?.quote?.header, "Swift")
        XCTAssertEqual(rich.runs.last?.quote?.code, true)
        XCTAssertEqual(rich.runs.last?.mono, true)
        XCTAssertTrue(out.allSatisfy { field($0, "replacement") == nil })
    }

    func testInsertionsDoNotInheritEitherNeighbourAndCanFillEmptyText() throws {
        let insert = mark(1, 0, ["replacement": .string("📅"), "link": .string("event")])
        let out = try runs("ab", .list([mark(0, 1, ["italic": .bool(true)]), insert, mark(1, 1, ["mono": .bool(true)])]))
        XCTAssertEqual(out, [.record(["text": .string("a"), "italic": .bool(true)]),
                             .record(["text": .string("📅"), "link": .string("event")]),
                             .record(["text": .string("b"), "mono": .bool(true)])])
        XCTAssertEqual(try runs("", .list([mark(0, 0, ["replacement": .string("now")])])), [.record(["text": .string("now")])])
    }

    func testConflictingReplacementIsDiscardedAndDeletionClipsSurroundingMarks() throws {
        let out = try runs("abcde", .list([
            mark(2, 2, ["replacement": .string("later"), "link": .string("wrong")]),
            mark(1, 2, ["replacement": .string("X")]),
            mark(3, Int.max, ["replacement": .string("")]),
            mark(0, 4, ["underline": .bool(true)])
        ]))
        XCTAssertEqual(out, [.record(["text": .string("a"), "underline": .bool(true)]),
                             .record(["text": .string("X"), "underline": .bool(true)])])
    }

    func testHostEditsMapByInputIndexAndRespectUTF8Limit() throws {
        let edit = try XCTUnwrap(LoomTextEdits("😀bc", marks: [
            (NSRange(location: 3, length: 1), nil), (NSRange(location: 1, length: 2), "x"),
            (NSRange(location: NSNotFound, length: Int.max), "ignored"), (NSRange(location: 2, length: 1), "overlap")
        ]))
        XCTAssertEqual(edit.text, "xc")
        XCTAssertEqual(edit.ranges, [NSRange(location: 1, length: 1), NSRange(location: 0, length: 1), nil, nil])
        let large = String(repeating: "😀", count: VM.stringLimit / 4)
        XCTAssertNil(LoomTextEdits("a", marks: [(NSRange(location: 0, length: 0), large)]))
    }
}
