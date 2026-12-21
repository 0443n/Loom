import Foundation
import LoomCore

final class Field {
    weak var element: Element?
    let id: String
    private(set) var text: String
    private(set) var caret: Int
    private(set) var anchor: Int
    private var undo: [(String, Int)] = []
    var shift = 0.0

    init(_ element: Element) {
        self.element = element
        id = element.style.id
        text = Self.text(element)
        caret = text.count
        anchor = text.count
    }

    static func takes(_ e: Element) -> Bool { e.kind == .textField || e.kind == .searchField || e.kind == .tokenField }
    static func text(_ e: Element) -> String { e.style.text }

    static func block(_ e: Element, _ type: Typesetter, width: CGFloat) -> TextBlock {
        let s = e.style
        let inset = CGFloat(8)
        var shown = text(e)
        if s.secure { shown = String(repeating: "•", count: shown.count) }
        let ink = shown.isEmpty ? type.palette.ink(s.tint, "secondary") : type.palette.ink(e.effectiveForeground, "text")
        let label = shown.isEmpty ? s.placeholder : shown
        let multiline = e.kind == .textField && s.lineLimit > 1
        return type.block(Typesetter.Key(spans: [Span(text: label.isEmpty ? "\u{200b}" : label, face: type.palette.face(e.effectiveFont), ink: ink)],
                                         width: multiline ? Double(max(1, width - inset * 2)) : .infinity, limit: multiline ? s.lineLimit : 1, truncation: multiline ? 0 : 3))
    }

    var selection: Range<Int> { min(caret, anchor)..<max(caret, anchor) }

    func bytes(_ index: Int, secure: Bool) -> Int { secure ? index * 3 : text.prefix(index).utf8.count }

    func index(byte: Int, secure: Bool) -> Int {
        if secure { return min(text.count, byte / 3) }
        var seen = 0
        for (i, c) in text.enumerated() {
            if seen >= byte { return i }
            seen += c.utf8.count
        }
        return text.count
    }

    func sync() {
        guard let element else { return }
        let current = Self.text(element)
        guard current != text else { return }
        text = current
        caret = min(caret, text.count)
        anchor = min(anchor, text.count)
    }

    func place(_ index: Int, extending: Bool) {
        caret = max(0, min(text.count, index))
        if !extending { anchor = caret }
    }

    func selectAll() {
        anchor = 0
        caret = text.count
    }

    var selected: String { String(text.dropFirst(selection.lowerBound).prefix(selection.count)) }

    func replace(_ range: Range<Int>, _ insert: String) {
        undo.append((text, caret))
        if undo.count > 200 { undo.removeFirst() }
        text = text.prefix(range.lowerBound) + insert + text.dropFirst(range.upperBound)
        caret = range.lowerBound + insert.count
        anchor = caret
    }

    func revert() {
        guard let (old, at) = undo.popLast() else { return }
        text = old
        caret = min(at, old.count)
        anchor = caret
    }

    func word(_ direction: Int) -> Int {
        let characters = Array(text)
        var i = caret
        func skip(_ letters: Bool) {
            while direction < 0 ? i > 0 : i < characters.count {
                let c = characters[direction < 0 ? i - 1 : i]
                guard (c.isLetter || c.isNumber) == letters else { return }
                i += direction
            }
        }
        skip(false)
        skip(true)
        return i
    }
}
