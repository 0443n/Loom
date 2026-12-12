import XCTest
import LoomCompiler
import LoomCore

final class PropertyExpressionReuseTests: XCTestCase {
    func testCanonicalEquivalentsKeepLiteralSpellingWhenInternedAndDecoded() throws {
        let short = "é"
        let long = "e\u{301}"
        let values = [short, long, long, short, short + long, long + short, "K", "\u{212A}"]
        let rows = values.map { value in
            """
            Text("\(value)")
            Text(utf16(prefix + "\(value)"))
            Text(prefix + "\(value)")
            let nested = ["title": ["\(value)"]]
            Text(prefix + nested.title[0])
            """
        }
        let source = """
        state prefix = ""
        on update() { prefix = "!" }
        VStack {
            \(rows.joined(separator: "\n"))
        }
        """
        let original = try LoomCompiler.compile(source)
        for document in [original, try Document(data: original.encoded())] {
            let runtime = LoomRuntime(document: document)
            for prefix in ["", "!"] {
                if !prefix.isEmpty {
                    XCTAssertTrue(runtime.handle("update", []))
                    _ = runtime.flush()
                }
                let expected = values.flatMap { [$0, String((prefix + $0).utf16.count), prefix + $0, prefix + $0] }
                let actual = runtime.root.children.map { $0.style.text }
                XCTAssertEqual(actual.count, expected.count)
                for (value, reference) in zip(actual, expected) {
                    XCTAssertEqual(Array(value.utf8), Array(reference.utf8))
                }
            }
        }
    }

    func testRepeatedFieldReadsAndEnumConversionsReuseTheirFirstExpression() throws {
        let source = """
        enum Status { idle, busy }
        state item = ["title": "First", "label": "Second"]
        state choice = "idle"
        on update() { item = ["title": "Next", "label": "Other"]; choice = "busy" }
        VStack {
            Text(item.title)
            Text(item.label)
            Text(item.title)
            Text(Status.from(choice))
            Text(Status.from(choice))
        }
        """
        let document = try LoomCompiler.compile(source)
        let decoded = try Document(data: document.encoded())
        let nodes = decoded.nodes[Int(decoded.root)].children.map { decoded.nodes[Int($0)] }
        let indices = nodes.compactMap { node -> Int32? in
            guard case let .expr(index)? = node.prop(.text) else { return nil }
            return index
        }
        XCTAssertEqual(indices, [0, 1, 0, 3, 3])
        XCTAssertEqual(decoded.exprs.count, 6)
        XCTAssertEqual(decoded.exprs.prefix(2).map { $0.fieldDeps.map(\.name) }, [["title"], ["label"]])
        let runtime = LoomRuntime(document: decoded)
        func labels() -> [String] {
            var text: [String] = []
            runtime.root.forEachDescendant { if $0.kind == .text { text.append($0.style.text) } }
            return text
        }
        XCTAssertEqual(labels(), ["First", "Second", "First", "idle", "idle"])
        XCTAssertTrue(runtime.handle("update", []))
        _ = runtime.flush()
        XCTAssertEqual(labels(), ["Next", "Other", "Next", "busy", "busy"])
    }

    func testLiteralAndDynamicPropertiesReevaluateWithTheirExistingHelpers() throws {
        let source = #"""
        enum Status { idle, busy(string) }
        state amount = 2
        state status: Status = Status.busy("working")
        on update(next) { amount = next; status = Status.idle }
        VStack {
            Text("Fixed")
            Text("Count: \(amount + 1)")
            Text(match(status, Status.busy, label => label, "Waiting"))
        }
        """#
        let compilation = try LoomCompiler.compileWithSourceMap(source)
        let bytes = compilation.document.encoded()
        XCTAssertEqual(try LoomCompiler.compile(source).encoded(), bytes)
        let decoded = try Document(data: bytes)
        let runtime = LoomRuntime(document: decoded)
        func labels() -> [String] {
            var text: [String] = []
            runtime.root.forEachDescendant { if $0.kind == .text { text.append($0.style.text) } }
            return text
        }
        XCTAssertEqual(labels(), ["Fixed", "Count: 3", "working"])
        XCTAssertTrue(runtime.handle("update", [.int(5)]))
        _ = runtime.flush()
        XCTAssertEqual(labels(), ["Fixed", "Count: 6", "Waiting"])
        XCTAssertEqual(decoded.encoded(), bytes)
        XCTAssertEqual(compilation.sourceMap.count, 4)
    }

    func testPropertiesOverTheFoldBudgetStillRunWithTheirExistingLambda() throws {
        let source = #"""
        VStack {
            Text("\(count(map(range(20000), i => ["id": i])))")
            Text("\(count(map(range(20000), i => ["id": i])))")
            Text("After")
        }
        """#
        let document = try LoomCompiler.compile(source)
        let decoded = try Document(data: document.encoded())
        let runtime = LoomRuntime(document: decoded, trust: .app)
        var text: [String] = []
        runtime.root.forEachDescendant { if $0.kind == .text { text.append($0.style.text) } }
        XCTAssertEqual(text, ["20000", "20000", "After"])
    }
}
