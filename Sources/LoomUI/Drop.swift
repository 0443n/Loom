import AppKit
import LoomCore

final class LoomDropSession {
    struct Target {
        weak var element: Element?
    }

    let kinds: UInt8
    let files: [String]
    let text: String
    let pasteboard: String
    var targets: [Target] = []

    init(kinds: UInt8, files: [String], text: String, pasteboard: String) {
        self.kinds = kinds
        self.files = files
        self.text = text
        self.pasteboard = pasteboard
    }

    convenience init(_ board: NSPasteboard) {
        let types = Set(board.types ?? [])
        var files: [String] = []
        if types.contains(.fileURL), let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            files = urls.map(\.path)
        }
        if files.isEmpty, types.contains(LoomDropSession.filenames), let list = board.propertyList(forType: LoomDropSession.filenames) as? [String] {
            files = list
        }
        var kinds: UInt8 = 0
        if !files.isEmpty { kinds |= DropKinds.files }
        if types.contains(.tiff) || types.contains(.png) { kinds |= DropKinds.image }
        let text = types.contains(.string) ? (board.string(forType: .string) ?? "") : ""
        if types.contains(.string) { kinds |= DropKinds.text }
        self.init(kinds: kinds, files: files, text: text, pasteboard: board.name.rawValue)
    }

    static let filenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, filenames, .tiff, .png, .string]

    static func types(_ kinds: UInt8) -> [NSPasteboard.PasteboardType] {
        var types: [NSPasteboard.PasteboardType] = []
        if kinds & DropKinds.files != 0 { types += [.fileURL, filenames] }
        if kinds & DropKinds.image != 0 { types += [.tiff, .png] }
        if kinds & DropKinds.text != 0 { types.append(.string) }
        return types
    }

    func hoverArguments(contents: Bool) -> [Value] {
        [DropKinds.list(kinds), .list(contents ? files.map { .string($0) } : []), .string(contents ? text : "")]
    }
    var dropArguments: [Value] { hoverArguments(contents: true) + [.string(pasteboard)] }
}

public protocol LoomHostDropTarget: AnyObject {
    var dropTypes: [NSPasteboard.PasteboardType] { get }
    func update(_ sender: NSDraggingInfo) -> NSDragOperation
    func perform(_ sender: NSDraggingInfo) -> Bool
    func exit()
}

final class LoomDropShieldView: NSView {
    weak var owner: LoomView?
    var kinds: UInt8 = 0

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.draggingEntered(sender) ?? [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.draggingUpdated(sender) ?? [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { owner?.draggingExited(sender) }
    override func draggingEnded(_ sender: NSDraggingInfo) { owner?.draggingEnded(sender) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { owner?.prepareForDragOperation(sender) ?? false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { owner?.performDragOperation(sender) ?? false }
}

extension LoomView {
    func hostDropTarget(for board: NSPasteboard) -> LoomHostDropTarget? {
        guard let hostDrop, board.availableType(from: hostDrop.dropTypes) != nil else { return nil }
        return hostDrop
    }

    func syncDropShield() {
        var area = CGRect.null
        var kinds: UInt8 = 0
        for anchor in renderer.raised.values {
            guard let e = anchor.element, e.rendered, e.style.onDrop != nil || e.style.onDropHover != nil, !e.style.disabled, !e.style.hidden else { continue }
            area = area.union(rect(of: e))
            kinds |= e.style.dropKinds
        }
        area = area.intersection(bounds)
        guard !area.isNull, !area.isEmpty else {
            if let shield = dropShield {
                dropShield = nil
                shield.unregisterDraggedTypes()
                shield.removeFromSuperview()
            }
            return
        }
        let shield: LoomDropShieldView
        if let existing = dropShield {
            shield = existing
        } else {
            shield = LoomDropShieldView(frame: area)
            shield.owner = self
            dropShield = shield
        }
        if shield.kinds != kinds {
            shield.kinds = kinds
            shield.unregisterDraggedTypes()
            shield.registerForDraggedTypes(LoomDropSession.types(kinds))
        }
        if shield.frame != area { shield.frame = area }
        if shield.superview !== self || subviews.last !== shield { addSubview(shield, positioned: .above, relativeTo: nil) }
    }

    func registerDropTypesIfNeeded() {
        guard runtime.dropTargets, !dropRegistered else { return }
        dropRegistered = true
        registerForDraggedTypes(LoomDropSession.types)
    }

    private func accepts(_ e: Element, _ kinds: UInt8) -> Bool {
        (e.style.onDrop != nil || e.style.onDropHover != nil) && !e.style.disabled && e.style.dropKinds & kinds != 0
    }

    private func dropChain(_ session: LoomDropSession, at p: CGPoint) -> [Element] {
        guard let (top, _) = hit(runtime.root, p, { self.accepts($0, session.kinds) }) else { return [] }
        var chain: [Element] = []
        var e: Element? = top
        while let x = e {
            if accepts(x, session.kinds) { chain.append(x) }
            e = x.parent
        }
        return chain.reversed()
    }

    @discardableResult
    private func retarget(_ session: LoomDropSession, at p: CGPoint?) -> Bool {
        let chain = p.map { dropChain(session, at: $0) } ?? []
        let old = session.targets.compactMap(\.element)
        let left = old.filter { o in !chain.contains { $0 === o } }
        let entered = chain.filter { c in !old.contains { $0 === c } }
        session.targets = chain.map { LoomDropSession.Target(element: $0) }
        let arguments = session.hoverArguments(contents: trust >= .app)
        for e in left.reversed() {
            if let action = e.style.onDropHover { runtime.perform(action: action, on: e, arguments: [.bool(false)] + arguments) }
        }
        for e in entered {
            if let action = e.style.onDropHover { runtime.perform(action: action, on: e, arguments: [.bool(true)] + arguments) }
        }
        return !left.isEmpty || !entered.isEmpty
    }

    private func dragOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let session = dropSession, session.kinds != 0 else { return [] }
        let p = convert(sender.draggingLocation, from: nil)
        if retarget(session, at: p) {
            updateNow()
            if retarget(session, at: p) { updateNow() }
        }
        return session.targets.isEmpty ? [] : .copy
    }

    private func endDropSession() {
        guard let session = dropSession else { return }
        dropSession = nil
        if retarget(session, at: nil) { updateNow() }
    }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let host = hostDropTarget(for: sender.draggingPasteboard) { return host.update(sender) }
        if let operation = documentTextInput?.dragOperation(sender, at: convert(sender.draggingLocation, from: nil)) { return operation }
        endDropSession()
        dropSession = LoomDropSession(sender.draggingPasteboard)
        return dragOperation(sender)
    }

    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let host = hostDropTarget(for: sender.draggingPasteboard) { return host.update(sender) }
        if let operation = documentTextInput?.dragOperation(sender, at: convert(sender.draggingLocation, from: nil)) { return operation }
        return dragOperation(sender)
    }

    public override func draggingExited(_ sender: NSDraggingInfo?) {
        hostDrop?.exit()
        documentTextInput?.endDrag()
        endDropSession()
    }

    public override func draggingEnded(_ sender: NSDraggingInfo) {
        hostDrop?.exit()
        documentTextInput?.endDrag()
        endDropSession()
    }

    public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let host = hostDropTarget(for: sender.draggingPasteboard) { return !host.update(sender).isEmpty }
        return dropSession != nil || documentTextInput != nil
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let host = hostDropTarget(for: sender.draggingPasteboard) { return host.perform(sender) }
        if let input = documentTextInput, let handled = input.performDrop(sender, at: convert(sender.draggingLocation, from: nil)) {
            input.endDrag()
            return handled
        }
        guard let session = dropSession else { return false }
        let p = convert(sender.draggingLocation, from: nil)
        let target = hit(runtime.root, p, { self.accepts($0, session.kinds) && $0.style.onDrop != nil })?.0
        if let e = target, let action = e.style.onDrop {
            runtime.perform(action: action, on: e, arguments: session.dropArguments)
        }
        endDropSession()
        return target != nil
    }
}
