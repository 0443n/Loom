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
}
