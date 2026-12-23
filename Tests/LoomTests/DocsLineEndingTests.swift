import XCTest
@testable import LoomCompiler

final class DocsLineEndingTests: XCTestCase {
    private func narrow(_ text: String) -> String { text.replacingOccurrences(of: "\r\n", with: "\n") }
    private func wide(_ text: String) -> String { narrow(text).replacingOccurrences(of: "\n", with: "\r\n") }

    func testEveryModifierIsDescribedWithCRLF() {
        let pages = LoomDocs.symbolPages.map { ($0, LoomDocs.page($0) ?? "") }
        let expected = LoomDocCatalog.parsePages(pages.map { ($0.0, narrow($0.1)) })
        let docs = LoomDocCatalog.parsePages(pages.map { ($0.0, wide($0.1)) })
        XCTAssertEqual(docs.views, expected.views)
        XCTAssertEqual(docs.modifiers, expected.modifiers)
        XCTAssertEqual(LoomDocCatalog.languageModifierDocs, expected.modifiers)
    }

    func testComponentsKeepTheirDescriptionAndAShortSnippetWithCRLF() throws {
        let table = "| Component | Call | Text |\n|---|---|---|\n| `Foo` | `Foo` | First |\n| `Bar` | `Bar` | Second |\n"
        XCTAssertEqual(LoomDocCatalog.parsePreludeTable(wide(table)), LoomDocCatalog.parsePreludeTable(table))
        XCTAssertEqual(LoomDocCatalog.parsePreludeTable(table).count, 2)

        let rows = (0..<20).map { "        Text(\"\($0)\")\n" }.joined()
        let component = "component Long() {\n    VStack {\n\(rows)    }\n}\n"
        func snippet(_ source: String) throws -> String {
            let entry = try XCTUnwrap(LoomDocCatalog.preludeEntries(from: source).first)
            guard case let .prelude(_, _, snippet) = entry.sourceLocation else { XCTFail(); return "" }
            return snippet
        }
        XCTAssertEqual(try snippet(wide(component)), try snippet(component))
        XCTAssertTrue(try snippet(component).hasSuffix("…"))
    }

    func testAFunctionLookupReturnsItsOwnLinesWithCRLF() throws {
        let page = try XCTUnwrap(LoomDocs.page("stdlib"))
        let expected = DocsStdlib.lines("split", in: narrow(page))
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(DocsStdlib.lines("split", in: wide(page)), expected)
        XCTAssertEqual(DocsStdlib.lines("split"), expected)
    }

    func testSearchExcerptsAndChunksAreTheSameWithCRLF() throws {
        let page = try XCTUnwrap(LoomDocs.page("text"))
        let excerpt = LoomDocText.excerpt(narrow(page), matching: ["kerning"])
        XCTAssertFalse(excerpt.isEmpty)
        XCTAssertEqual(LoomDocText.excerpt(wide(page), matching: ["kerning"]), excerpt)
        let chunks = LoomDocs.chunked(narrow(page), maxBytes: 2000)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertEqual(LoomDocs.chunked(wide(page), maxBytes: 2000), chunks)
    }
}
