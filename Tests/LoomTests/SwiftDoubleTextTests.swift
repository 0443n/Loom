import Foundation
import XCTest
@testable import LoomCore

final class SwiftDoubleTextTests: XCTestCase {
    private let libs = LoomLibraries.standard

    private static let parseCorpus = [
        "", " ", "0", "00", "1", "-1", "+1", " 1", "1 ", "1,5", ".", ".5", "5.", "0.1", "1.23", "3.333333333", "1e3", "1E-3", "1e", "e3",
        "0x1p3", "0x10", "inf", "-inf", "infinity", "nan", "NaN", "1e400", "-1e400", "4.9e-324", "1e-400", "..1", "1..", "1.2.3",
        "123456789012345678901234567890", "9007199254740993", "0.30000000000000004", "١", "1_000", "abc", "1a",
    ]

    private static let printCorpus: [Double] = [
        0, -0.0, 1, -1, 0.1, 0.1 * 3, 0.29 * 100, 3.69, 3 * 1.23, 1e15, 1e16, 1.5e16, 123456789012345680, 1e-4, 5e-5, 1e-7,
        2.5, 1.0 / 3, 9007199254740993, 4.9e-324, 1.7976931348623157e308, 12.345, 100, 3.0000000000000004,
    ]

    func testParsingMatchesSwiftDoubleFromString() {
        for text in Self.parseCorpus {
            let expected = Double(text).flatMap { $0.isFinite ? Value.double($0) : nil } ?? .null
            XCTAssertEqual(libs.callPure("text.double", [.string(text)]), expected, text)
        }
        XCTAssertEqual(libs.callPure("text.double", [.int(5)]), .null)
        XCTAssertEqual(libs.callPure("text.double", [.string(String(repeating: "1", count: 2000))]), .null)
    }

    func testPrintingMatchesSwiftDoubleDescription() {
        for value in Self.printCorpus {
            XCTAssertEqual(libs.callPure("format.double", [.double(value)]), .string("\(value)"), "\(value)")
        }
        XCTAssertEqual(libs.callPure("format.double", [.int(3)]), .string("3.0"))
        XCTAssertEqual(libs.callPure("format.double", [.double(.infinity)]), .null)
        XCTAssertEqual(libs.callPure("format.double", [.double(.nan)]), .null)
    }

    func testRoundTripThroughBothBuiltins() {
        for text in ["1.23", "0.1", "3.333333333", "20"] {
            let parsed = libs.callPure("text.double", [.string(text)])
            XCTAssertEqual(libs.callPure("format.double", [parsed]), .string("\(Double(text)!)"), text)
        }
    }
}
