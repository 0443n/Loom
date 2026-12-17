import AppKit
import CoreText
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class TextFontInkTests: XCTestCase {
    private func run(_ expression: String, _ arguments: [Value] = [], trust: LoomTrust = .untrusted) throws -> Value {
        let doc = try LoomCompiler.compile("import text\nstate out = nil\non run(a, b, c) { out = \(expression) }\nText(\"\")")
        let runtime = LoomRuntime(document: doc, libraries: .standard, trust: trust)
        _ = runtime.handle("run", arguments + [Value](repeating: .null, count: 3 - arguments.count))
        XCTAssertNil(runtime.lastActionError)
        return runtime.value(of: "out") ?? .null
    }

    private func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        guard #available(macOS 10.15, *), let descriptor = font.fontDescriptor.withDesign(.rounded) else { return font }
        return NSFont(descriptor: descriptor, size: size) ?? font
    }

    func testFontMetricsEqualNSFont() throws {
        let cases: [(Value, NSFont)] = [
            (["size": 34, "weight": "bold", "design": "rounded"], rounded(34, .bold)),
            (["size": 22.667, "weight": "bold", "design": "rounded"], rounded(22.667, .bold)),
            (["size": 22, "weight": "bold", "design": "rounded"], rounded(22, .bold)),
            (["size": 13, "weight": "semibold", "design": "rounded"], rounded(13, .semibold)),
            (["size": 13, "weight": "medium"], .systemFont(ofSize: 13, weight: .medium)),
            (["size": 11, "weight": "medium"], .systemFont(ofSize: 11, weight: .medium)),
            (["size": 15, "name": "Menlo-Regular"], try XCTUnwrap(NSFont(name: "Menlo-Regular", size: 15))),
            (13, .systemFont(ofSize: 13)),
        ]
        for (value, font) in cases {
            guard case let .record(r) = try run("text.font(a)", [value]) else { return XCTFail("no record for \(value)") }
            XCTAssertEqual(r.count, 5)
            for (name, expected) in [("ascender", font.ascender), ("descender", font.descender), ("leading", font.leading), ("capHeight", font.capHeight), ("xHeight", font.xHeight)] {
                XCTAssertEqual(try XCTUnwrap(r[name]?.asDouble), Double(expected), accuracy: 0.0001, "\(name) \(value)")
            }
            XCTAssertLessThan(r["descender"]?.asDouble ?? 0, 0)
        }
    }
}
