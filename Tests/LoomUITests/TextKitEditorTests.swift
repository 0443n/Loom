import AppKit
import LoomCore
import LoomUI
import XCTest

final class TextKitEditorTests: XCTestCase {
    private let font = NSFont.systemFont(ofSize: 13)
    private let notFound = NSRange(location: NSNotFound, length: 0)

    private func makeEditor(width: CGFloat = 300) -> (editor: LoomTextKitEditor, view: LoomView, window: NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 120, y: 140, width: width, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
        let view = LoomView(document: Document(nodes: [Node(kind: .spacer)]), trust: .app, usesContextInk: true)
        view.frame = NSRect(x: 0, y: 0, width: width, height: 200)
        window.contentView?.addSubview(view)
        let editor = LoomTextKitEditor(attributes: [.font: font, .foregroundColor: NSColor.black])
        editor.caretBlinkInterval = 0
        editor.textInset = CGSize(width: 6, height: 4)
        editor.attach(to: view)
        return (editor, view, window)
    }

    private func screenRect(_ rect: NSRect, in view: LoomView, window: NSWindow) -> NSRect {
        window.convertToScreen(view.convert(rect, to: nil))
    }

    func testInsertTextUsesTypingAttributesAndReplacementRange() {
        let (editor, view, _) = makeEditor()
        view.insertText("Hello", replacementRange: notFound)
        XCTAssertEqual(editor.string, "Hello")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 5, length: 0))
        XCTAssertEqual(editor.textStorage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, font)
        view.insertText(NSAttributedString(string: "J", attributes: [.font: NSFont.boldSystemFont(ofSize: 30)]), replacementRange: NSRange(location: 0, length: 1))
        XCTAssertEqual(editor.string, "Jello")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertEqual(editor.textStorage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, font)
        XCTAssertFalse(view.hasMarkedText())
    }

    func testMarkedTextSelectionAndUnmark() {
        let (editor, view, _) = makeEditor()
        view.insertText("ab", replacementRange: notFound)
        view.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        XCTAssertEqual(editor.string, "abk")
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(view.markedRange(), NSRange(location: 2, length: 1))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
        view.setMarkedText("かな", selectedRange: NSRange(location: 0, length: 1), replacementRange: notFound)
        XCTAssertEqual(editor.string, "abかな")
        XCTAssertEqual(view.markedRange(), NSRange(location: 2, length: 2))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 1))
        XCTAssertEqual(view.attributedSubstring(forProposedRange: view.markedRange(), actualRange: nil)?.string, "かな")
        view.unmarkText()
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.markedRange().location, NSNotFound)
        XCTAssertEqual(editor.string, "abかな")
    }

    func testInsertTextCommitsMarkedText() {
        let (editor, view, _) = makeEditor()
        view.insertText("ab", replacementRange: notFound)
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        view.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: notFound)
        view.insertText("日本", replacementRange: notFound)
        XCTAssertEqual(editor.string, "ab日本")
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertEqual(editor.textStorage.attribute(.foregroundColor, at: 3, effectiveRange: nil) as? NSColor, NSColor.black)
    }

    func testEmptyMarkedTextCancelsCompositionAndRestoresSelection() {
        let (editor, view, _) = makeEditor()
        view.insertText("hello", replacementRange: notFound)
        editor.select(NSRange(location: 1, length: 3))
        view.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        XCTAssertEqual(editor.string, "hxo")
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: notFound)
        XCTAssertEqual(editor.string, "hello")
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.selectedRange(), NSRange(location: 1, length: 3))
    }

    func testAttributedSubstringClampsAndReportsActualRange() {
        let (editor, view, _) = makeEditor()
        defer { withExtendedLifetime(editor) {} }
        view.insertText("Hello", replacementRange: notFound)
        var actual = NSRange(location: 0, length: 0)
        XCTAssertEqual(view.attributedSubstring(forProposedRange: NSRange(location: 3, length: 10), actualRange: &actual)?.string, "lo")
        XCTAssertEqual(actual, NSRange(location: 3, length: 2))
        XCTAssertNil(view.attributedSubstring(forProposedRange: NSRange(location: 9, length: 1), actualRange: nil))
        XCTAssertNil(view.attributedSubstring(forProposedRange: notFound, actualRange: nil))
        XCTAssertEqual(view.attributedSubstring(forProposedRange: NSRange(location: 5, length: 0), actualRange: &actual)?.length, 0)
        XCTAssertEqual(actual, NSRange(location: 5, length: 0))
    }

    func testFirstRectIsClippedToTheFirstLineInScreenCoordinates() throws {
        let (editor, view, window) = makeEditor()
        view.insertText("first line", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        view.insertText("second", replacementRange: notFound)
        var actual = NSRange(location: 0, length: 0)
        let whole = view.firstRect(forCharacterRange: NSRange(location: 0, length: 17), actualRange: &actual)
        XCTAssertEqual(actual.location, 0)
        XCTAssertTrue(actual.length == 10 || actual.length == 11, "\(actual)")
        let local = try XCTUnwrap(editor.rect(for: NSRange(location: 0, length: 17)))
        XCTAssertEqual(whole, screenRect(local.rect, in: view, window: window))
        XCTAssertEqual(local.rect.minX, 6, accuracy: 0.5)
        XCTAssertEqual(local.rect.minY, 4, accuracy: 0.5)
        XCTAssertGreaterThan(whole.minX, window.frame.minX)
        XCTAssertGreaterThan(whole.height, font.pointSize)

        let second = view.firstRect(forCharacterRange: NSRange(location: 11, length: 6), actualRange: &actual)
        XCTAssertEqual(actual, NSRange(location: 11, length: 6))
        XCTAssertLessThan(second.maxY, whole.maxY)
        XCTAssertEqual(second.minY, whole.minY - whole.height, accuracy: 0.5)

        let caret = view.firstRect(forCharacterRange: NSRange(location: 17, length: 0), actualRange: &actual)
        XCTAssertEqual(actual, NSRange(location: 17, length: 0))
        XCTAssertEqual(caret.minY, second.minY, accuracy: 0.5)
        XCTAssertEqual(caret.minX, second.maxX, accuracy: 0.5)
    }

    func testFirstRectForMarkedTextAndEmptyLines() {
        let (editor, view, window) = makeEditor()
        let empty = view.firstRect(forCharacterRange: NSRange(location: 0, length: 0), actualRange: nil)
        XCTAssertEqual(empty, screenRect(NSRect(x: 6, y: 4, width: 1, height: editor.caretRect(at: 0).height), in: view, window: window))
        XCTAssertGreaterThan(empty.height, 0)

        view.insertText("abc", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let afterNewline = editor.caretRect(at: 4)
        XCTAssertEqual(afterNewline.minX, 6, accuracy: 0.5)
        XCTAssertGreaterThan(afterNewline.minY, editor.caretRect(at: 0).maxY - 0.5)

        view.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: notFound)
        var actual = NSRange(location: 0, length: 0)
        let marked = view.firstRect(forCharacterRange: view.markedRange(), actualRange: &actual)
        XCTAssertEqual(actual, NSRange(location: 4, length: 2))
        XCTAssertEqual(marked.minY, screenRect(afterNewline, in: view, window: window).minY, accuracy: 0.5)
        XCTAssertGreaterThan(marked.width, 0)
        let caret = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        XCTAssertEqual(caret.minX, marked.maxX, accuracy: 0.5)
    }

    func testCharacterIndexForScreenPoint() {
        let (editor, view, window) = makeEditor()
        view.insertText("Hello world", replacementRange: notFound)
        let caret = editor.caretRect(at: 6)
        let point = screenRect(NSRect(x: caret.minX + 1, y: caret.midY, width: 0, height: 0), in: view, window: window).origin
        XCTAssertEqual(view.characterIndex(for: point), 6)
        let below = screenRect(NSRect(x: 2, y: 150, width: 0, height: 0), in: view, window: window).origin
        XCTAssertEqual(view.characterIndex(for: below), 11)
    }

    func testUndoAfterCommittedCompositionRestoresTheOriginalText() {
        let (editor, view, _) = makeEditor()
        view.insertText("hi", replacementRange: notFound)
        view.insertText(" ", replacementRange: notFound)
        view.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        view.insertText("漢", replacementRange: notFound)
        XCTAssertEqual(editor.string, "hi 漢")
        view.undo(nil)
        XCTAssertEqual(editor.string, "hi ")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
        view.undo(nil)
        XCTAssertEqual(editor.string, "")
        view.redo(nil)
        XCTAssertEqual(editor.string, "hi ")
        view.redo(nil)
        XCTAssertEqual(editor.string, "hi 漢")
    }

    func testTypingCoalescesUntilTheSelectionMoves() {
        let (editor, view, _) = makeEditor()
        for letter in ["a", "b", "c"] { view.insertText(letter, replacementRange: notFound) }
        view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        view.insertText("x", replacementRange: notFound)
        XCTAssertEqual(editor.string, "abxc")
        view.undo(nil)
        XCTAssertEqual(editor.string, "abc")
        view.undo(nil)
        XCTAssertEqual(editor.string, "")
        XCTAssertFalse(editor.undoManager?.canUndo ?? true)
    }

    func testDeletionAndMovementCommands() {
        let (editor, view, _) = makeEditor()
        view.insertText("one two 👍🏽", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(editor.string, "one two ")
        view.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
        XCTAssertEqual(editor.string, "one ")
        view.undo(nil)
        XCTAssertEqual(editor.string, "one two 👍🏽")
        view.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
        view.doCommand(by: #selector(NSResponder.moveWordRightAndModifySelection(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 3))
        view.doCommand(by: #selector(NSResponder.moveRight(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
        view.doCommand(by: #selector(NSResponder.moveToEndOfLine(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 12, length: 0))
        view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 8, length: 0))
        view.selectAll(nil)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 12))
    }

    func testVerticalMovementKeepsTheColumn() {
        let (editor, view, _) = makeEditor()
        view.insertText("abcdef\nab\nabcdef", replacementRange: notFound)
        editor.select(NSRange(location: 4, length: 0))
        view.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 9, length: 0))
        view.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 14, length: 0))
        view.doCommand(by: #selector(NSResponder.moveUp(_:)))
        view.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(view.selectedRange(), NSRange(location: 4, length: 0))
    }

    func testCopyAndPasteAttributedText() throws {
        let (editor, view, _) = makeEditor()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("loom.textkit.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        editor.pasteboard = pasteboard
        let bold = NSFont.boldSystemFont(ofSize: 15)
        editor.setAttributedText(NSAttributedString(string: "bold", attributes: [.font: bold]))
        editor.select(NSRange(location: 0, length: 4))
        XCTAssertTrue(view.validateUserInterfaceItem(NSMenuItem(title: "", action: #selector(NSText.copy(_:)), keyEquivalent: "")))
        XCTAssertTrue(view.tryToPerform(#selector(NSText.copy(_:)), with: nil))
        XCTAssertEqual(pasteboard.string(forType: .string), "bold")
        XCTAssertNotNil(pasteboard.data(forType: .rtf))

        editor.select(NSRange(location: 4, length: 0))
        editor.typingAttributes = [.font: font]
        view.paste(nil)
        XCTAssertEqual(editor.string, "boldbold")
        XCTAssertEqual(editor.textStorage.attribute(.font, at: 5, effectiveRange: nil) as? NSFont, font)

        editor.allowsRichPaste = true
        view.paste(nil)
        XCTAssertEqual(editor.string, "boldboldbold")
        let pasted = try XCTUnwrap(editor.textStorage.attribute(.font, at: 9, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(NSFontManager.shared.traits(of: pasted).contains(.boldFontMask))

        editor.select(NSRange(location: 0, length: 4))
        view.cut(nil)
        XCTAssertEqual(editor.string, "boldbold")
        view.undo(nil)
        XCTAssertEqual(editor.string, "boldboldbold")
    }

    func testShouldChangeTextRejectsEdits() {
        let (editor, view, _) = makeEditor()
        editor.shouldChangeText = { range, text in range.location + text.length <= 3 }
        view.insertText("abc", replacementRange: notFound)
        view.insertText("d", replacementRange: notFound)
        XCTAssertEqual(editor.string, "abc")
        view.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0), replacementRange: notFound)
        view.unmarkText()
        XCTAssertEqual(editor.string, "abc")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testCommandHandlerRunsFirst() {
        let (editor, view, _) = makeEditor()
        var sent = 0
        editor.commandHandler = { action, _ in
            guard action == #selector(NSResponder.insertNewline(_:)) else { return false }
            sent += 1
            return true
        }
        view.insertText("hi", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, 1)
        XCTAssertEqual(editor.string, "hi")
    }

    func testAccessibilityExposesTheEditableText() {
        let (editor, view, _) = makeEditor()
        view.insertText("one", replacementRange: notFound)
        view.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        view.insertText("two", replacementRange: notFound)
        XCTAssertEqual(view.accessibilityRole(), .textArea)
        XCTAssertEqual(view.accessibilityValue() as? String, "one\ntwo")
        XCTAssertEqual(view.accessibilityNumberOfCharacters(), 7)
        XCTAssertEqual(view.accessibilityRange(forLine: 1), NSRange(location: 4, length: 3))
        XCTAssertEqual(view.accessibilityLine(for: 5), 1)
        view.setAccessibilitySelectedTextRange(NSRange(location: 0, length: 3))
        XCTAssertEqual(view.accessibilitySelectedText(), "one")
        XCTAssertEqual(editor.selection, NSRange(location: 0, length: 3))
        XCTAssertGreaterThan(view.accessibilityFrame(for: NSRange(location: 4, length: 3)).width, 0)
    }

    func testPaintDrawsTextSelectionAndCaret() throws {
        let (editor, view, window) = makeEditor(width: 120)
        editor.selectionColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        editor.caretColor = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        editor.caretWidth = 2
        window.makeFirstResponder(view)
        view.insertText("MMMM", replacementRange: notFound)
        editor.select(NSRange(location: 0, length: 2))
        let selection = try XCTUnwrap(editor.rect(for: NSRange(location: 0, length: 2))).rect
        var image = try render(editor.paint, size: CGSize(width: 120, height: 40))
        assertColor(color(in: image, at: CGPoint(x: selection.minX + 1, y: selection.minY + 1)), red: 1, green: 0, blue: 0)
        editor.select(NSRange(location: 4, length: 0))
        let caret = editor.caretRect(at: 4)
        image = try render(editor.paint, size: CGSize(width: 120, height: 40))
        assertColor(color(in: image, at: CGPoint(x: caret.midX, y: caret.midY)), red: 0, green: 0, blue: 1)
        var dark = 0
        for x in 6..<Int(caret.minX) {
            if let pixel = color(in: image, at: CGPoint(x: CGFloat(x) + 0.5, y: caret.midY)), pixel.brightnessComponent < 0.5 { dark += 1 }
        }
        XCTAssertGreaterThan(dark, 4)
    }

    private func render(_ paint: LoomContextPaint, size: CGSize) throws -> NSBitmapImageRep {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                              bytesPerRow: Int(size.width) * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        XCTAssertTrue(paint.draw(in: context, dirtyRect: CGRect(origin: .zero, size: size)))
        NSGraphicsContext.restoreGraphicsState()
        return NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
    }

    private func assertColor(_ color: NSColor?, red: CGFloat, green: CGFloat, blue: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        guard let color else { return XCTFail("no pixel", file: file, line: line) }
        let measured = [color.redComponent, color.greenComponent, color.blueComponent]
        let expected = [red, green, blue]
        for (value, target) in zip(measured, expected) {
            XCTAssertTrue(target == 1 ? value > 0.8 : value < 0.35, "\(measured) is not \(expected)", file: file, line: line)
        }
    }

    private func color(in image: NSBitmapImageRep, at point: CGPoint) -> NSColor? {
        image.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB)
    }
}
