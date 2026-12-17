import Dispatch
import XCTest
@testable import LoomCompiler
import LoomCore

final class CodegenStackDepthTests: XCTestCase {
    private static func parenthesized(_ depth: Int) -> String {
        "Text(str(" + String(repeating: "(1 + ", count: depth) + "1" + String(repeating: ")", count: depth) + "))"
    }

    private static func calls(_ depth: Int) -> String {
        "Text(str(" + String(repeating: "abs(1 - ", count: depth) + "2" + String(repeating: ")", count: depth) + "))"
    }

    private static func userCalls(_ depth: Int) -> String {
        "func step(x) = x * 2 - 1\nText(str(" + String(repeating: "step(", count: depth) + "1" + String(repeating: ")", count: depth) + "))"
    }

    private static func chain(_ operators: Int) -> String {
        "Text(str(1" + (0..<operators).map { [" + ", " * ", " - "][$0 % 3] + "2" }.joined() + "))"
    }

    private static func deepest(_ make: (Int) -> String) -> (depth: Int, source: String) {
        for depth in stride(from: Parser.maxDepth, through: 1, by: -1) {
            let source = make(depth)
            if (try? LoomCompiler.compile(source)) != nil { return (depth, source) }
        }
        return (0, make(0))
    }

    func testDeeplyNestedArithmeticCompilesOnDispatchWorkers() throws {
        let cases = [Self.deepest(Self.parenthesized), Self.deepest(Self.calls), Self.deepest(Self.userCalls), Self.deepest(Self.chain)]
        XCTAssertEqual(cases.map(\.depth), [Parser.maxDepth / 2 - 3, Parser.maxDepth / 2 - 3, Parser.maxDepth / 2 - 3, Parser.maxDepth])
        let expected = try cases.map { try LoomCompiler.compile($0.source).encoded() }
        DispatchQueue.concurrentPerform(iterations: 12) { index in
            let variant = index % cases.count
            let compiled = try? LoomCompiler.compile(cases[variant].source).encoded()
            XCTAssertEqual(compiled, expected[variant])
        }
    }

    func testNestingPastTheParserLimitIsRejected() {
        XCTAssertThrowsError(try LoomCompiler.compile(Self.parenthesized(Parser.maxDepth + 1)))
    }
}
