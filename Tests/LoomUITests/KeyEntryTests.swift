import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class KeyEntryTests: XCTestCase {
    func make(text: String = "12.5", selection: [Int] = [4, 4], locked: Bool = false) throws -> (NSWindow, LoomView) {
        let doc = try LoomCompiler.compile("""
        state text = "\(text)"
        state sel = \(selection)
        state locked = \(locked)
        state edits = []
        state submits = 0
        VStack(spacing: 0) {
            Button("Before") { }.id("before")
            ZStack {
                Text(text)
                KeyEntry(text: text, selection: sel).fillWidth().fillHeight().id("entry").disabled(locked)
                    .accessibility(label: "Amount", value: text + " TON")
                    .onChange { edits = edits + [newValue] }.onTap { submits += 1 }
            }.frame(width: 200, height: 40)
            Button("After") { }.id("after")
        }.padding(20)
        """)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = LoomView(document: doc, context: LoomUIContext(theme: .light, localize: { $0 }), frame: NSRect(x: 0, y: 0, width: 300, height: 200), trust: .app)
        window.contentView = view
        view.updateNow()
        return (window, view)
    }

    func entry(_ view: LoomView) throws -> LoomKeyEntryView {
        let e = try XCTUnwrap(view.element(id: "entry"))
        XCTAssertEqual(e.kind, .keyEntry)
        return try XCTUnwrap((view.nativeControl(for: e) as? LoomKeyEntryControl)?.entry)
    }

    func key(_ code: UInt16, _ view: NSView, _ characters: String, _ flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: view.window?.windowNumber ?? 0, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        view.keyDown(with: event)
    }

    func edits(_ view: LoomView) -> [LoomRecord] {
        guard case let .list(items) = view.runtime.value(of: "edits") ?? .null else { return [] }
        return items.compactMap { item -> LoomRecord? in
            guard case let .record(fields) = item else { return nil }
            return fields
        }
    }

    func describe(_ fields: LoomRecord) -> String {
        let kind = fields["kind"]?.text ?? ""
        switch kind {
        case "insert", "paste", "set": return kind + ":" + (fields["text"]?.text ?? "")
        case "command": return (fields["name"]?.text ?? "") + (fields["shift"]?.isTruthy == true ? "+shift" : "")
        case "focus": return fields["focused"]?.isTruthy == true ? "focus" : "blur"
        case "select": return "select:\(fields["start"]?.asInt ?? -1)-\(fields["end"]?.asInt ?? -1)"
        default: return kind
        }
    }

    func log(_ view: LoomView) -> [String] {
        edits(view).map(describe).filter { $0 != "focus" && $0 != "blur" }
    }

    func testItIsAFocusableNativeEntryOverTheElement() throws {
        let (window, view) = try make()
        let field = try entry(view)
        let e = try XCTUnwrap(view.element(id: "entry"))
        XCTAssertEqual(field.frame.size, e.frame.size)
        XCTAssertEqual(field.text, "12.5")
        XCTAssertEqual(field.selection, 4..<4)
        XCTAssertTrue(view.firstTextInputResponder() === field)
        view.focus(e)
        XCTAssertTrue(window.firstResponder === field)
        XCTAssertTrue(view.focusesKeyEntry)
        XCTAssertTrue(view.focusesKeyField)
        XCTAssertTrue(view.keyFieldTakes(123))
        XCTAssertEqual(edits(view).map(describe), ["focus"])
    }

    func testTypedCharactersAndEditingKeysArriveAsRecords() throws {
        let (window, view) = try make()
        let field = try entry(view)
        window.makeFirstResponder(field)
        key(18, field, "1")
        key(47, field, ".")
        key(43, field, ",")
        key(51, field, "\u{7F}")
        key(117, field, "\u{F728}")
        key(123, field, "\u{F702}")
        key(124, field, "\u{F703}")
        key(123, field, "\u{F702}", .shift)
        key(115, field, "\u{F729}")
        key(119, field, "\u{F72B}")
        key(119, field, "\u{F72B}", .shift)
        key(126, field, "\u{F700}")
        key(125, field, "\u{F701}")
        key(123, field, "\u{F702}", .command)
        key(124, field, "\u{F703}", .command)
        XCTAssertEqual(log(view), [
            "insert:1", "insert:.", "insert:,", "deleteBackward", "deleteForward",
            "left", "right", "left+shift", "home", "end", "end+shift", "home", "end", "home", "end",
        ])
    }

    func testReturnSubmitsTabMovesFocusAndSelectAllIsACommand() throws {
        let (window, view) = try make()
        let field = try entry(view)
        window.makeFirstResponder(field)
        key(36, field, "\r")
        XCTAssertEqual(view.runtime.value(of: "submits")?.asInt, 1)
        field.selectAll(nil)
        XCTAssertEqual(log(view), ["selectAll"])
        key(48, field, "\t")
        XCTAssertFalse(window.firstResponder === field)
        XCTAssertEqual(view.focused?.style.id, "after")
        XCTAssertEqual(edits(view).map(describe).last, "blur")
    }

    func testPasteSendsThePasteboardTextAndCopyTakesTheSelection() throws {
        let (window, view) = try make(text: "1234.5", selection: [1, 3])
        let field = try entry(view)
        window.makeFirstResponder(field)
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let saved { pasteboard.setString(saved, forType: .string) }
        }
        field.copy(nil)
        XCTAssertEqual(pasteboard.string(forType: .string), "23")
        pasteboard.clearContents()
        pasteboard.setString("7,25", forType: .string)
        field.paste(nil)
        field.cut(nil)
        XCTAssertEqual(pasteboard.string(forType: .string), "23")
        XCTAssertEqual(log(view), ["paste:7,25", "cut"])
    }

    func testClicksReportThePointAndWhetherTheEntryWasFocused() throws {
        let (window, view) = try make()
        let field = try entry(view)
        let point = field.convert(NSPoint(x: 30, y: 10), to: nil)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        field.mouseDown(with: down)
        field.mouseDown(with: down)
        let clicks = edits(view).filter { $0["kind"]?.text == "click" }
        XCTAssertEqual(clicks.count, 2)
        XCTAssertEqual(clicks.map { $0["wasFocused"]?.isTruthy }, [false, true])
        XCTAssertEqual(clicks.first?["x"]?.asDouble ?? -1, 30, accuracy: 0.001)
        XCTAssertTrue(window.firstResponder === field)
    }

    func testLockedEntryIgnoresEdits() throws {
        let (window, view) = try make(locked: true)
        let field = try entry(view)
        window.makeFirstResponder(field)
        key(18, field, "1")
        key(51, field, "\u{7F}")
        field.paste(nil)
        field.selectAll(nil)
        field.setAccessibilityValue("5")
        XCTAssertEqual(log(view), [])
    }

    func testVoiceOverSeesATextFieldAndCanSetItsValue() throws {
        let (window, view) = try make(text: "1234.5", selection: [2, 4])
        let field = try entry(view)
        XCTAssertEqual(field.accessibilityRole(), .textField)
        XCTAssertEqual(field.accessibilityLabel(), "Amount")
        XCTAssertEqual(field.accessibilityValue() as? String, "1234.5")
        XCTAssertEqual(field.accessibilityValueDescription(), "1234.5 TON")
        XCTAssertEqual(field.accessibilitySelectedTextRange(), NSRange(location: 2, length: 2))
        XCTAssertEqual(field.accessibilitySelectedText(), "34")
        XCTAssertEqual(field.accessibilityNumberOfCharacters(), 6)
        XCTAssertTrue(field.isAccessibilitySelectorAllowed(#selector(NSView.setAccessibilityValue(_:))))
        XCTAssertTrue(view.accessibilityChildren()?.contains { ($0 as AnyObject) === field } ?? false)
        field.setAccessibilityValue("7")
        field.setAccessibilitySelectedTextRange(NSRange(location: 1, length: 3))
        XCTAssertEqual(log(view), ["set:7", "select:1-4"])
        field.setAccessibilityFocused(true)
        XCTAssertTrue(window.firstResponder === field)
    }

    func testTheDocumentDrivesTextAndSelection() throws {
        let (_, view) = try make()
        let field = try entry(view)
        view.runtime.set("text", .string("9.75"))
        view.runtime.set("sel", .list([.int(0), .int(4)]))
        view.updateNow()
        XCTAssertEqual(field.text, "9.75")
        XCTAssertEqual(field.selection, 0..<4)
        XCTAssertEqual(field.accessibilitySelectedText(), "9.75")
    }
}
