import AppKit
import LoomCore
import LoomUI
import XCTest

final class TextKitEditorBridgeTests: XCTestCase {
    private func makeEditor() -> (editor: LoomTextKitEditor, view: LoomView, window: NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 120, y: 140, width: 300, height: 120), styleMask: [.borderless], backing: .buffered, defer: true)
        let view = LoomView(document: Document(nodes: [Node(kind: .spacer)]), trust: .app, usesContextInk: true)
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 120)
        window.contentView?.addSubview(view)
        let editor = LoomTextKitEditor(attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
        editor.caretBlinkInterval = 0
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.attach(to: view)
        return (editor, view, window)
    }

    func testEditMenuActionsReachTheEditorThroughTheResponderChain() throws {
        let (editor, view, _) = makeEditor()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("loom.textkit.bridge.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        editor.pasteboard = pasteboard
        editor.allowsRichPaste = true
        editor.setAttributedText(NSAttributedString(string: "hello world", attributes: [.font: NSFont.systemFont(ofSize: 15)]))
        let delete = NSSelectorFromString("delete:")
        let plain = NSSelectorFromString("pasteAsPlainText:")
        XCTAssertTrue(view.responds(to: delete))
        XCTAssertTrue(view.responds(to: plain))
        let deleteItem = NSMenuItem(title: "", action: delete, keyEquivalent: "")
        XCTAssertFalse(view.validateUserInterfaceItem(deleteItem))
        editor.select(NSRange(location: 5, length: 6))
        XCTAssertTrue(view.validateUserInterfaceItem(deleteItem))
        view.perform(delete, with: nil)
        XCTAssertEqual(editor.string, "hello")

        pasteboard.clearContents()
        pasteboard.writeObjects([NSAttributedString(string: " big", attributes: [.font: NSFont.boldSystemFont(ofSize: 30)])])
        view.perform(plain, with: nil)
        XCTAssertEqual(editor.string, "hello big")
        XCTAssertEqual(editor.textStorage.attribute(.font, at: 7, effectiveRange: nil) as? NSFont, NSFont.systemFont(ofSize: 15))
    }

    func testSpellingTogglesValidateWithStateAndToggleThroughTheView() {
        let (editor, view, _) = makeEditor()
        let toggle = NSSelectorFromString("toggleContinuousSpellChecking:")
        XCTAssertTrue(view.responds(to: toggle))
        let item = NSMenuItem(title: "", action: toggle, keyEquivalent: "")
        XCTAssertTrue(view.validateUserInterfaceItem(item))
        XCTAssertEqual(item.state, .off)
        view.perform(toggle, with: item)
        XCTAssertTrue(editor.isContinuousSpellCheckingEnabled)
        XCTAssertTrue(view.validateUserInterfaceItem(item))
        XCTAssertEqual(item.state, .on)
        for name in ["toggleGrammarChecking:", "toggleAutomaticSpellingCorrection:", "toggleAutomaticQuoteSubstitution:",
                     "toggleAutomaticDashSubstitution:", "toggleAutomaticTextReplacement:", "checkSpelling:", "showGuessPanel:"] {
            XCTAssertTrue(view.responds(to: NSSelectorFromString(name)), name)
        }
    }

    func testDetachedViewDoesNotClaimEditorActions() {
        let (editor, view, _) = makeEditor()
        editor.detach()
        XCTAssertFalse(view.responds(to: NSSelectorFromString("delete:")))
        XCTAssertFalse(view.responds(to: NSSelectorFromString("toggleContinuousSpellChecking:")))
        XCTAssertFalse(view.responds(to: NSSelectorFromString("paste:")))
    }
}
