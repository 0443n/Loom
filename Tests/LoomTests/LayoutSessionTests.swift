import LoomCompiler
import LoomCore
import XCTest

final class LayoutSessionTests: XCTestCase {
    func testDocumentStateAndViewportDriveTheLiveTree() throws {
        let document = try LoomCompiler.compile("""
        state title = ""
        VStack(spacing: 4) {
            Text(title).font(size: 18)
            Image("avatar")
            Text(spans: [["text": "Hi "], ["text": "👋", "weight": "bold"]])
            Text("**link** [here](open)").markdown()
        }
        """)
        let session = LoomLayoutSession(document: document, state: ["title": .string("One")], measurer: FixedMeasurer())
        let root = session.layout(in: CGSize(width: 240, height: 200))
        let children = root.layoutChildren
        XCTAssertEqual(children.count, 4)
        let title = try XCTUnwrap(children.first)
        XCTAssertEqual(title.textRuns.string, "One")
        XCTAssertEqual(title.effectiveFont.size, 18)
        XCTAssertEqual(title.frame.size, CGSize(width: 21, height: 16))
        let image = try XCTUnwrap(children.first { $0.kind == .image })
        XCTAssertEqual(image.style.image, "avatar")
        XCTAssertEqual(image.frame.minY, title.frame.maxY + 4)
        XCTAssertEqual(image.frame.size, CGSize(width: 20, height: 20))
        let rich = try XCTUnwrap(children.first { $0.textRuns.string == "Hi 👋" })
        XCTAssertEqual(rich.textRuns.rich.runs.last?.weight, "bold")
        XCTAssertEqual(rich.textRuns.rich.runs.last?.range, NSRange(location: 3, length: 2))
        XCTAssertEqual(children.last?.textRuns.string, "link here")
        XCTAssertEqual(children.last?.textRuns.rich.links.first?.target, "open")

        session.runtime.set("title", .string("Changed"))
        let resized = session.layout(in: CGSize(width: 180, height: 300))
        XCTAssertTrue(root === resized)
        XCTAssertEqual(resized.frame.size, CGSize(width: 180, height: 300))
        XCTAssertEqual(title.textRuns.string, "Changed")
        XCTAssertEqual(title.frame.width, 49)
    }

    func testHostMeasuresDocumentExpressionsBeforeInitialLayout() throws {
        final class Host: TextMeasurer, LoomSpanTextLayout {
            func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { .zero }
            func imageSize(_ element: Element) -> CGSize { .zero }
            func loomSpanTextSize(_ spans: Value, style: Style, maxWidth: CGFloat, lineLimit: Int?) -> (size: CGSize, lines: Int)? {
                XCTAssertEqual(LoomSpans.plainText(spans), "ab")
                XCTAssertEqual(style.font.size, 17)
                XCTAssertEqual(maxWidth, 81)
                XCTAssertEqual(lineLimit, 2)
                return (CGSize(width: 15.5, height: 24), 1)
            }
        }
        let doc = try LoomCompiler.compile("""
        import text
        VStack {
            Text(str(text.measure("ab", 17, 81, 2)[0]))
            Text(str(text.size([["text": "ab"]], ["size": 17], 81, 2)[0]))
            Text(str(text.measure("", 17)[2]))
        }
        """, libraries: .standard)
        let session = LoomLayoutSession(document: doc, measurer: Host())
        let root = session.layout(in: CGSize(width: 200, height: 80))
        XCTAssertEqual(root.layoutChildren.map { $0.style.text }, ["16", "15.5", "0"])
    }
}
