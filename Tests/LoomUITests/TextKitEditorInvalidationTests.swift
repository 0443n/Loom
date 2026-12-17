import AppKit
import LoomCore
@testable import LoomUI
import XCTest

final class TextKitEditorInvalidationTests: XCTestCase {
    func testCaretBlinkAndCaretMovesInvalidateOnlyTheCaret() throws {
        let window = NSWindow(contentRect: NSRect(x: 120, y: 140, width: 300, height: 120), styleMask: [.borderless], backing: .buffered, defer: true)
        let view = LoomView(document: Document(nodes: [Node(kind: .spacer)]), trust: .app, usesContextInk: true)
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 120)
        window.contentView?.addSubview(view)
        let editor = LoomTextKitEditor(attributes: [.font: NSFont.systemFont(ofSize: 15)])
        editor.caretBlinkInterval = 0
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.attach(to: view)
        window.makeFirstResponder(view)
        view.insertText("hello world", replacementRange: NSRange(location: NSNotFound, length: 0))
        let far = NSRect(x: 250, y: 90, width: 20, height: 20)

        editor.blinkCaret()
        var dirty = try XCTUnwrap(editor.invalidatedArea)
        XCTAssertTrue(dirty.contains(editor.caretRect(at: 11)))
        XCTAssertFalse(dirty.intersects(editor.caretRect(at: 0)))
        XCTAssertLessThan(dirty.width, 10)
        XCTAssertTrue(view.needsDisplay)

        view.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
        dirty = try XCTUnwrap(editor.invalidatedArea)
        XCTAssertTrue(dirty.contains(editor.caretRect(at: 0)))
        XCTAssertTrue(dirty.contains(editor.caretRect(at: 11)))
        XCTAssertFalse(dirty.intersects(far))

        editor.select(NSRange(location: 0, length: 5))
        dirty = try XCTUnwrap(editor.invalidatedArea)
        XCTAssertTrue(dirty.contains(try XCTUnwrap(editor.rect(for: NSRange(location: 0, length: 5))).rect))

        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertNil(editor.invalidatedArea)
    }
}
