import AppKit
import LoomCore
import LoomUI
import XCTest

final class TextKitEditorServicesTests: XCTestCase {
    func testServicesSendAndReturnTheSelection() throws {
        let view = LoomView(document: Document(nodes: [Node(kind: .spacer)]), trust: .app, usesContextInk: true)
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 100)
        let editor = LoomTextKitEditor(attributes: [.font: NSFont.systemFont(ofSize: 15)])
        editor.caretBlinkInterval = 0
        editor.attach(to: view)
        editor.setAttributedText(NSAttributedString(string: "make upper", attributes: [.font: NSFont.systemFont(ofSize: 15)]))
        XCTAssertNil(view.validRequestor(forSendType: .string, returnType: nil) as? LoomView)
        XCTAssertTrue(view.validRequestor(forSendType: nil, returnType: .string) as? LoomView === view)
        editor.select(NSRange(location: 5, length: 5))
        XCTAssertTrue(view.validRequestor(forSendType: .string, returnType: .string) as? LoomView === view)
        XCTAssertNil(view.validRequestor(forSendType: .tiff, returnType: nil) as? LoomView)

        let board = NSPasteboard(name: NSPasteboard.Name("loom.textkit.services.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        XCTAssertTrue(view.writeSelection(to: board, types: [.string, .rtf]))
        XCTAssertEqual(board.string(forType: .string), "upper")
        XCTAssertNotNil(board.data(forType: .rtf))
        board.clearContents()
        board.setString("UPPER", forType: .string)
        XCTAssertTrue(view.readSelection(from: board))
        XCTAssertEqual(editor.string, "make UPPER")
        view.undo(nil)
        XCTAssertEqual(editor.string, "make upper")

        editor.isEditable = false
        XCTAssertNil(view.validRequestor(forSendType: .string, returnType: .string) as? LoomView)
        XCTAssertTrue(view.validRequestor(forSendType: .string, returnType: nil) as? LoomView === view)
        editor.detach()
        XCTAssertNil(view.validRequestor(forSendType: .string, returnType: nil) as? LoomView)
    }
}
