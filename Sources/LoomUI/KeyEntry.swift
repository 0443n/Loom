import AppKit
import LoomCore

extension LoomView {
    public var focusesKeyEntry: Bool {
        guard let entry = window?.firstResponder as? LoomKeyEntryView else { return false }
        return entry.isDescendant(of: self)
    }

    func moveFocus(from entry: LoomKeyEntryView, forward: Bool) {
        if let element = focusables().first(where: { (natives[ObjectIdentifier($0)] as? LoomKeyEntryControl)?.entry === entry }) {
            focused = element
        }
        moveFocus(forward: forward)
    }
}

final class LoomKeyEntryControl: LoomNativeTextInput {
    let entry = LoomKeyEntryView()
    var onSubmit: ((String) -> Void)?

    var view: NSView { entry }
    var responder: NSResponder? { entry }

    init(_ element: Element, changed: @escaping (Value) -> Void) {
        entry.send = { fields in changed(.record(fields)) }
        entry.submit = { [weak self] in
            guard let self else { return }
            self.onSubmit?(self.entry.text)
        }
        apply(element)
    }

    func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        apply(element)
    }

    private func apply(_ element: Element) {
        let style = element.style
        let selection = LoomKeyEntryView.selection(style.markers)
        entry.configure(text: style.text, selection: selection, label: style.accessibilityLabel, spoken: style.accessibilityValue.asString ?? "", locked: style.disabled)
    }

    func shake() {
        LoomView.beep()
    }

    func shake(silent: Bool) {
        if !silent { LoomView.beep() }
    }
}

public final class LoomKeyEntryView: NSView {
    var send: ([String: Value]) -> Void = { _ in }
    var submit: () -> Void = {}

    public private(set) var text = ""
    public private(set) var selection = 0..<0
    private(set) var label = ""
    private(set) var spoken = ""
    private(set) var locked = false

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var isFocused: Bool { window?.firstResponder === self }

    static func selection(_ value: Value) -> Range<Int> {
        guard case let .list(items) = value, let first = items.first?.asInt else { return 0..<0 }
        let last = items.count > 1 ? items[1].asInt ?? first : first
        return min(first, last)..<max(first, last)
    }

    func configure(text: String, selection: Range<Int>, label: String, spoken: String, locked: Bool) {
        let count = text.count
        let clamped = min(max(0, selection.lowerBound), count)..<min(max(0, selection.upperBound), count)
        let textChanged = text != self.text
        let selectionChanged = clamped != self.selection
        self.text = text
        self.selection = clamped
        self.label = label
        self.spoken = spoken
        self.locked = locked
        guard isFocused else { return }
        if textChanged { NSAccessibility.post(element: self, notification: .valueChanged) }
        if textChanged || selectionChanged { NSAccessibility.post(element: self, notification: .selectedTextChanged) }
    }

    public override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { send(["kind": .string("focus"), "focused": .bool(true)]) }
        return accepted
    }

    public override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { send(["kind": .string("focus"), "focused": .bool(false)]) }
        return accepted
    }

    public override func resetCursorRects() {
        addCursorRect(bounds, cursor: .iBeam)
    }

    public override func mouseDown(with event: NSEvent) {
        let wasFocused = isFocused
        if !wasFocused, window?.makeFirstResponder(self) != true { return }
        pointer("click", event, wasFocused: wasFocused)
    }

    public override func mouseDragged(with event: NSEvent) {
        guard isFocused else { return }
        pointer("drag", event, wasFocused: true)
    }

    private func pointer(_ kind: String, _ event: NSEvent, wasFocused: Bool) {
        guard !locked else { return }
        let point = convert(event.locationInWindow, from: nil)
        send([
            "kind": .string(kind),
            "x": .double(Double(point.x)),
            "y": .double(Double(point.y)),
            "clicks": .int(event.clickCount),
            "shift": .bool(event.modifierFlags.contains(.shift)),
            "wasFocused": .bool(wasFocused),
        ])
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 48 {
            moveFocus(forward: !event.modifierFlags.contains(.shift))
            return
        }
        guard !locked else { return }
        if event.keyCode == 115 || event.keyCode == 119 {
            command(event.keyCode == 115 ? "home" : "end", shift: event.modifierFlags.contains(.shift))
            return
        }
        interpretKeyEvents([event])
    }

    public override func insertText(_ insertString: Any) {
        let string = (insertString as? NSAttributedString)?.string ?? (insertString as? String) ?? ""
        guard !string.isEmpty, !locked else { return }
        send(["kind": .string("insert"), "text": .string(string)])
    }

    private static let commands: [String: (name: String, shift: Bool)] = [
        "deleteBackward:": ("deleteBackward", false),
        "deleteBackwardByDecomposingPreviousCharacter:": ("deleteBackward", false),
        "deleteForward:": ("deleteForward", false),
        "deleteWordBackward:": ("deleteToStart", false),
        "deleteToBeginningOfLine:": ("deleteToStart", false),
        "deleteToBeginningOfParagraph:": ("deleteToStart", false),
        "deleteWordForward:": ("deleteToEnd", false),
        "deleteToEndOfLine:": ("deleteToEnd", false),
        "deleteToEndOfParagraph:": ("deleteToEnd", false),
        "moveLeft:": ("left", false),
        "moveBackward:": ("left", false),
        "moveRight:": ("right", false),
        "moveForward:": ("right", false),
        "moveLeftAndModifySelection:": ("left", true),
        "moveBackwardAndModifySelection:": ("left", true),
        "moveRightAndModifySelection:": ("right", true),
        "moveForwardAndModifySelection:": ("right", true),
        "moveUp:": ("home", false),
        "moveWordLeft:": ("home", false),
        "moveWordBackward:": ("home", false),
        "moveToBeginningOfLine:": ("home", false),
        "moveToLeftEndOfLine:": ("home", false),
        "moveToBeginningOfParagraph:": ("home", false),
        "moveToBeginningOfDocument:": ("home", false),
        "scrollToBeginningOfDocument:": ("home", false),
        "moveUpAndModifySelection:": ("home", true),
        "moveWordLeftAndModifySelection:": ("home", true),
        "moveWordBackwardAndModifySelection:": ("home", true),
        "moveToBeginningOfLineAndModifySelection:": ("home", true),
        "moveToLeftEndOfLineAndModifySelection:": ("home", true),
        "moveParagraphBackwardAndModifySelection:": ("home", true),
        "moveToBeginningOfDocumentAndModifySelection:": ("home", true),
        "moveDown:": ("end", false),
        "moveWordRight:": ("end", false),
        "moveWordForward:": ("end", false),
        "moveToEndOfLine:": ("end", false),
        "moveToRightEndOfLine:": ("end", false),
        "moveToEndOfParagraph:": ("end", false),
        "moveToEndOfDocument:": ("end", false),
        "scrollToEndOfDocument:": ("end", false),
        "moveDownAndModifySelection:": ("end", true),
        "moveWordRightAndModifySelection:": ("end", true),
        "moveWordForwardAndModifySelection:": ("end", true),
        "moveToEndOfLineAndModifySelection:": ("end", true),
        "moveToRightEndOfLineAndModifySelection:": ("end", true),
        "moveParagraphForwardAndModifySelection:": ("end", true),
        "moveToEndOfDocumentAndModifySelection:": ("end", true),
    ]

    public override func doCommand(by selector: Selector) {
        let name = NSStringFromSelector(selector)
        switch name {
        case "insertNewline:", "insertLineBreak:", "insertNewlineIgnoringFieldEditor:":
            submit()
        case "insertTab:", "insertTabIgnoringFieldEditor:":
            moveFocus(forward: true)
        case "insertBacktab:":
            moveFocus(forward: false)
        case "selectAll:":
            selectAll(nil)
        case "cancelOperation:":
            nextResponder?.doCommand(by: selector)
        default:
            guard let command = LoomKeyEntryView.commands[name], !locked else { return }
            self.command(command.name, shift: command.shift)
        }
    }

    private func command(_ name: String, shift: Bool) {
        send(["kind": .string("command"), "name": .string(name), "shift": .bool(shift)])
    }

    private func moveFocus(forward: Bool) {
        var ancestor = superview
        while let view = ancestor, !(view is LoomView) { ancestor = view.superview }
        if let loom = ancestor as? LoomView {
            loom.moveFocus(from: self, forward: forward)
        } else if forward {
            window?.selectNextKeyView(self)
        } else {
            window?.selectPreviousKeyView(self)
        }
    }

    public override func selectAll(_ sender: Any?) {
        guard !locked else { return }
        command("selectAll", shift: false)
    }

    private var selectedText: String {
        let characters = Array(text)
        guard selection.lowerBound < selection.upperBound, selection.upperBound <= characters.count else { return "" }
        return String(characters[selection])
    }

    @objc public func copy(_ sender: Any?) {
        let selected = selectedText
        guard !selected.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selected, forType: .string)
    }

    @objc public func cut(_ sender: Any?) {
        guard !locked, !selectedText.isEmpty else { return }
        copy(sender)
        command("cut", shift: false)
    }

    @objc public func paste(_ sender: Any?) {
        guard !locked, let string = NSPasteboard.general.string(forType: .string) else { return }
        send(["kind": .string("paste"), "text": .string(string)])
    }

    @objc public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): return !selectedText.isEmpty
        case #selector(cut(_:)): return !locked && !selectedText.isEmpty
        case #selector(paste(_:)): return !locked && NSPasteboard.general.string(forType: .string) != nil
        case #selector(selectAll(_:)): return !locked && !text.isEmpty
        default: return true
        }
    }

    private func utf16Range(_ range: Range<Int>) -> NSRange {
        let characters = Array(text)
        let start = String(characters[0..<min(range.lowerBound, characters.count)]).utf16.count
        let length = String(characters[min(range.lowerBound, characters.count)..<min(range.upperBound, characters.count)]).utf16.count
        return NSRange(location: start, length: length)
    }

    private func characterRange(_ range: NSRange) -> Range<Int> {
        let utf16 = text.utf16
        let lower = min(max(0, range.location), utf16.count)
        let upper = min(max(lower, range.location + range.length), utf16.count)
        guard let start = utf16.index(utf16.startIndex, offsetBy: lower, limitedBy: utf16.endIndex),
              let end = utf16.index(utf16.startIndex, offsetBy: upper, limitedBy: utf16.endIndex) else { return 0..<0 }
        let from = text.distance(from: text.startIndex, to: start.samePosition(in: text) ?? text.startIndex)
        let to = text.distance(from: text.startIndex, to: end.samePosition(in: text) ?? text.endIndex)
        return from..<max(from, to)
    }

    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    public override func accessibilityLabel() -> String? { label.isEmpty ? nil : label }
    public override func accessibilityValue() -> Any? { text }
    public override func accessibilityValueDescription() -> String? { spoken.isEmpty ? nil : spoken }
    public override func isAccessibilityEnabled() -> Bool { !locked }
    public override func isAccessibilityFocused() -> Bool { isFocused }
    public override func accessibilityNumberOfCharacters() -> Int { text.utf16.count }
    public override func accessibilityInsertionPointLineNumber() -> Int { 0 }
    public override func accessibilitySelectedTextRange() -> NSRange { utf16Range(selection) }
    public override func accessibilitySelectedText() -> String? { selectedText }
    public override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: text.utf16.count) }
    public override func accessibilityString(for range: NSRange) -> String? { (text as NSString).substring(with: NSIntersectionRange(range, NSRange(location: 0, length: text.utf16.count))) }
    public override func accessibilityLine(for index: Int) -> Int { 0 }
    public override func accessibilityRange(forLine line: Int) -> NSRange { NSRange(location: 0, length: text.utf16.count) }

    public override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(setAccessibilityValue(_:)) || selector == #selector(setAccessibilitySelectedTextRange(_:)) { return !locked }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    public override func setAccessibilityFocused(_ focused: Bool) {
        if focused, !isFocused { window?.makeFirstResponder(self) }
    }

    public override func setAccessibilityValue(_ value: Any?) {
        guard !locked else { return }
        let string = (value as? String) ?? (value as? NSAttributedString)?.string ?? ""
        send(["kind": .string("set"), "text": .string(string)])
    }

    public override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        guard !locked else { return }
        let characters = characterRange(range)
        send(["kind": .string("select"), "start": .int(characters.lowerBound), "end": .int(characters.upperBound)])
    }

    public override func accessibilityPerformConfirm() -> Bool {
        submit()
        return true
    }
}
