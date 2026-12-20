import AppKit
import LoomCore

public struct LoomTextMenu {
    public let event: NSEvent
    public let text: String
    public let link: String?
    public let attributedText: NSAttributedString?
    public let linkValue: Any?
    public let linkText: String?
    public let selectionRange: NSRange?
    public let selectionOnly: Bool
    public let spans: LoomRichText?

    public init(event: NSEvent, text: String, link: String?, attributedText: NSAttributedString? = nil, linkValue: Any? = nil, linkText: String? = nil, selectionRange: NSRange? = nil, selectionOnly: Bool = false, spans: LoomRichText? = nil) {
        self.event = event
        self.text = text
        self.link = link
        self.attributedText = attributedText
        self.linkValue = linkValue ?? link
        self.linkText = linkText ?? link
        self.selectionRange = selectionRange
        self.selectionOnly = selectionOnly
        self.spans = spans
    }
}

public struct LoomMarkdownLink: Hashable {
    public let target: String
}

public typealias LoomTextMenuPresenter = (LoomView, LoomTextMenu) -> Void
public typealias LoomTextCopier = (String) -> Bool
public typealias LoomAttributedTextCopier = (NSAttributedString) -> Bool

enum LoomTextMenuKind {
    case anywhere
    case linksOrSelection
}

extension LoomView {
    func textMenuKind(_ e: Element) -> LoomTextMenuKind? {
        guard e.kind == .text, !e.style.hidden else { return nil }
        if e.style.onLink != nil { return .anywhere }
        if TextSystem.hasMarkup(e), let box = e.textLayout as? TextBox, !box.links.isEmpty {
            var p = e.parent
            while let x = p {
                if x.style.onLink != nil { return .anywhere }
                p = x.parent
            }
        }
        return e.style.selectable ? .linksOrSelection : nil
    }

    func contextMenuElement(at point: CGPoint) -> Element? {
        let explicitMenu: (Element) -> Bool = { $0.style.onMenu != nil }
        guard let found = hitTextInteraction(at: point, matching: { explicitMenu($0) || (self.textMenu != nil && self.textMenuKind($0) != nil) },
                                             whenOccluded: explicitMenu)?.0 else { return nil }
        if found.style.onMenu != nil, found.style.yieldsToControls, controlAbove(found, at: point, scrollOnly: false) { return nil }
        return found
    }

    func preservesResponderForSelectionOnlyMenu(at point: CGPoint, passiveOnly: Bool = false) -> Bool {
        guard let selectionOnlyTextMenu, let element = contextMenuElement(at: point), element.style.onMenu == nil else { return false }
        if passiveOnly {
            guard element.kind == .text, !element.style.selectable, !element.style.disabled,
                  hit(runtime.root, point, { $0 === element || isInteractive($0) })?.0 === element else { return false }
        }
        return selectionOnlyTextMenu(element)
    }

    @discardableResult
    func openContextMenu(_ event: NSEvent, at p: CGPoint) -> Bool {
        if let hit = textActionHit(at: p) {
            if let element = hit.element, hasTextSelection(in: element), let box = textBox(element),
               box.selectionRects(textSelection.range).contains(where: { $0.standardized.contains(textPoint(element, box, root: p)) }),
               openTextMenu(element, event: event, at: p) { return true }
            menuEvent = event
            defer { menuEvent = nil }
            return performTextAction("menu", hit)
        }
        guard let e = contextMenuElement(at: p) else { return false }
        if e.style.onMenu != nil { return openMenu(e, event: event) }
        if openTextMenu(e, event: event, at: p) { return true }
        guard let target = menuTarget(e) else { return false }
        return openMenu(target, event: event)
    }

    func openTextMenu(_ e: Element, event: NSEvent, at p: CGPoint) -> Bool {
        guard textSelectionPermitted, let present = textMenu, let kind = textMenuKind(e), let box = textBox(e) else { return false }
        let local = textPoint(e, box, root: p)
        guard local.x >= 0, local.y >= 0, local.x <= box.size.width, local.y <= box.size.height else { return false }
        let selectionOnly = selectionOnlyTextMenu?(e) == true
        let nativeSelection = usesNativeParagraphTextInteraction || selectionOnly
        if nativeSelection, e.style.disabled { return false }
        let hit = usesNativeParagraphTextInteraction ? nil : box.linkHit(at: local)
        let link = usesNativeParagraphTextInteraction ? box.nativeParagraphLink(at: local)?.target : hit?.target
        let length = box.string.length
        var range: NSRange?
        if textSelection.element === e, textSelection.range.location != NSNotFound, textSelection.range.length > 0, NSMaxRange(textSelection.range) <= length {
            range = textSelection.range
        } else if kind == .anywhere || link != nil {
            range = hit?.range ?? box.wordRange(at: local, nativeParagraph: nativeSelection).flatMap { $0.length > 0 && NSMaxRange($0) <= length ? $0 : nil }
        }
        if kind == .linksOrSelection, range == nil { return false }
        if e.style.selectable, let r = range, textSelection.element !== e || textSelection.range != r {
            setTextSelection(e, r)
        }
        let text = range.map { box.string.substring(with: $0) } ?? (selectionOnly ? "" : box.string as String)
        let attributedRange = range ?? (nativeSelection ? nil : NSRange(location: 0, length: length))
        let attributed = attributedRange.flatMap { attributedText(in: $0, element: e, box: box) }
        let linkValue = link.map { self.linkValue($0, in: e) }
        let linkText = link.flatMap { target -> String? in
            if let range = hit?.range, NSMaxRange(range) <= length { return box.string.substring(with: range) }
            let word = box.wordRange(at: local, nativeParagraph: usesNativeParagraphTextInteraction)
            let candidates = box.links.filter { $0.target == target && NSMaxRange($0.range) <= length }
            let hit = candidates.first { l in word.map { NSIntersectionRange(l.range, $0).length > 0 } ?? false } ?? candidates.first
            return hit.map { box.string.substring(with: $0.range) }
        }
        menuEvent = event
        defer { menuEvent = nil }
        present(self, LoomTextMenu(event: event, text: text, link: link, attributedText: attributed, linkValue: linkValue, linkText: linkText,
                                   selectionRange: range, selectionOnly: selectionOnly, spans: range.flatMap(box.selectedSpans)))
        return true
    }

    public func nativeParagraphWordRange(at point: CGPoint) -> NSRange? {
        guard textSelectionPermitted, usesNativeParagraphTextInteraction,
              let (element, _) = hit(runtime.root, point, { $0.kind == .text && !$0.style.disabled }),
              let box = textBox(element), box.key.host != nil else { return nil }
        return box.wordRange(at: textPoint(element, box, root: point), nativeParagraph: true)
    }

    func linkValue(_ target: String, in e: Element) -> Any {
        if let value = runtime.libraries?.linkValue?(target) { return value }
        return e.style.spans == .null ? LoomMarkdownLink(target: target) : target
    }

    func attributedText(in range: NSRange, element: Element, box: TextBox) -> NSAttributedString? {
        if let source = originalTextForCopy?(element), source.string.utf16.elementsEqual((box.string as String).utf16) {
            guard range.location >= 0, range.location < source.length,
                  range.length > 0, range.length <= source.length - range.location else { return nil }
            return source.attributedSubstring(from: range)
        }
        if let source = nativeParagraphText, box.key.host != nil, box.string.isEqual(to: source.string) {
            guard range.location >= 0, range.location < source.length,
                  range.length > 0, range.length <= source.length - range.location else { return nil }
            return source.bridged.attributedSubstring(from: range)
        }
        return resolvingLinks(box.attributed(range), in: element)
    }

    func resolvingLinks(_ text: NSAttributedString?, in e: Element) -> NSAttributedString? {
        guard let text, runtime.libraries?.linkValue != nil || e.style.spans == .null else { return text }
        let out = NSMutableAttributedString(attributedString: text)
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let target = value as? String { out.addAttribute(.link, value: linkValue(target, in: e), range: range) }
        }
        return out
    }
}
