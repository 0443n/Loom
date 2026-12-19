import LoomCompiler
import LoomCore
import XCTest

final class ValuePlanTests: XCTestCase {
    func testRowPlanUsesTheDocumentFunctionForEachInput() throws {
        let document = try LoomCompiler.compile("""
        state metrics = nil
        func measure(m) = ["height": reduce(m.lines, m.inset * 2, (total, line) => total + line)]
        VStack {
            let result = measure(metrics)
            Spacer().frame(height: result.height)
        }
        """)
        let plan = try XCTUnwrap(LoomValuePlan(document: document, input: "metrics"))
        for n in [2, 7, 0, 2] {
            let result = plan.evaluate(.record(["lines": .list([.int(10), .int(15)]), "inset": .int(n)]))
            guard case let .record(row) = result else { return XCTFail("Expected row geometry") }
            XCTAssertEqual(row["height"]?.asInt, 25 + n * 2)
        }
        XCTAssertNil(LoomValuePlan(document: document, input: "other"))
    }

    func testPlanRejectsUnboundRowsAndAdditionalState() throws {
        for source in [
            "state row = nil\nVStack { Spacer() }",
            "state row = nil\nstate h = 5\nVStack { let size = row.h + h; Spacer().frame(height: size) }"
        ] {
            let document = try LoomCompiler.compile(source)
            XCTAssertNil(LoomValuePlan(document: document, input: "row"))
        }
    }
}
