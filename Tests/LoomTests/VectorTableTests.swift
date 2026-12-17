import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class VectorTableTests: XCTestCase {
    private func vector(_ body: String, size: Int = 20) throws -> LoomVector {
        try LoomSVG.compile("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(size)\" height=\"\(size)\" viewBox=\"0 0 \(size) \(size)\">\(body)</svg>").vector
    }

    func testTableRoundTripsNamedVectors() throws {
        let check = try vector("<path d=\"M2 10l5 5 11-11\" fill=\"none\" stroke=\"#000\" stroke-width=\"2\"/>")
        let dot = try vector("<circle cx=\"6\" cy=\"6\" r=\"4\" fill=\"#ff0000\"/>", size: 12)
        let bytes = try LoomVectorTable.encode([("Icon_Check", check), ("dot.small-1", dot)])
        let table = try LoomVectorTable(bytes: bytes)
        XCTAssertEqual(table.names, ["Icon_Check", "dot.small-1"])
        XCTAssertTrue(table.contains("Icon_Check"))
        XCTAssertFalse(table.contains("Icon_Missing"))
        XCTAssertEqual(table.vector(named: "Icon_Check"), check)
        XCTAssertEqual(table.vector(named: "dot.small-1")?.size, CGSize(width: 12, height: 12))
        XCTAssertNil(table.vector(named: "Icon_Missing"))
    }

    func testTableDecodesEachVectorOnce() throws {
        let table = try LoomVectorTable(bytes: LoomVectorTable.encode([("a", vector("<rect width=\"4\" height=\"4\"/>"))]))
        let first = try XCTUnwrap(table.vector(named: "a"))
        XCTAssertTrue(first === table.vector(named: "a"))
    }

    func testEncodeRejectsBadAndDuplicateNames() throws {
        let v = try vector("<rect width=\"4\" height=\"4\"/>")
        XCTAssertThrowsError(try LoomVectorTable.encode([("a", v), ("a", v)]))
        XCTAssertThrowsError(try LoomVectorTable.encode([("../a", v)]))
        XCTAssertThrowsError(try LoomVectorTable.encode([("", v)]))
        XCTAssertThrowsError(try LoomVectorTable.encode([(String(repeating: "x", count: 129), v)]))
    }

    func testDecodeRejectsDamagedTables() throws {
        let v = try vector("<rect width=\"4\" height=\"4\"/>")
        let good = try LoomVectorTable.encode([("a", v), ("b", v)])
        XCTAssertThrowsError(try LoomVectorTable(bytes: Array("LVT0".utf8) + Array(good.dropFirst(4))))
        XCTAssertThrowsError(try LoomVectorTable(bytes: Array(good.dropLast())))
        XCTAssertThrowsError(try LoomVectorTable(bytes: good + [0]))
        XCTAssertThrowsError(try LoomVectorTable(bytes: Array(good.prefix(6))))
        var oversized = good
        oversized[4] = 0xff
        oversized[5] = 0xff
        XCTAssertThrowsError(try LoomVectorTable(bytes: oversized))
    }

    func testCorruptVectorBodyDecodesToNil() throws {
        let v = try vector("<rect width=\"4\" height=\"4\"/>")
        var bytes = try LoomVectorTable.encode([("a", v)])
        let body = bytes.count - v.encoded().count
        for i in body..<min(bytes.count, body + 12) { bytes[i] = 0xff }
        let table = try LoomVectorTable(bytes: bytes)
        XCTAssertTrue(table.contains("a"))
        XCTAssertNil(table.vector(named: "a"))
        XCTAssertNil(table.vector(named: "a"))
    }
}
