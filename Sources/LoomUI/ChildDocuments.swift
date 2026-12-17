import AppKit
import LoomCore

public final class LoomChildDocument {
    public let document: Document
    public var trust: LoomTrust
    public var context: LoomUIContext?
    public var images: LoomImageSource?
    public var media: LoomNativeControlFactory?
    public var layers: LoomHostedLayerFactory?
    public var initialState: [String: Value]
    public var configure: ((LoomView) -> Void)?

    public init(document: Document, trust: LoomTrust = .user, context: LoomUIContext? = nil, images: LoomImageSource? = nil,
                media: LoomNativeControlFactory? = nil, layers: LoomHostedLayerFactory? = nil, initialState: [String: Value] = [:],
                configure: ((LoomView) -> Void)? = nil) {
        self.document = document
        self.trust = trust
        self.context = context
        self.images = images
        self.media = media
        self.layers = layers
        self.initialState = initialState
        self.configure = configure
    }

    func makeView(parentTrust: LoomTrust, theme: LoomTheme, state: Value) -> LoomView {
        let trust = min(self.trust, parentTrust)
        var initial = initialState
        if case let .record(fields) = state {
            for (name, value) in fields { initial[name] = value }
        }
        let view: LoomView
        if var context {
            context.theme = theme
            view = LoomView(document: document, context: context, initialState: initial, images: images, media: media, layers: layers, trust: trust)
        } else {
            view = LoomView(document: document, theme: theme, initialState: initial, images: images, media: media, layers: layers, trust: trust)
        }
        configure?(view)
        return view
    }
}

final class LoomChildDocumentControl: LoomNativeControl {
    let child: LoomView
    private var state: Value

    init(child: LoomView, state: Value) {
        self.child = child
        self.state = state
    }

    var view: NSView { child }

    func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        let next = element.style.embedState
        guard next != state else { return }
        let previous = state
        state = next
        guard case let .record(fields) = next else { return }
        let old: LoomRecord? = { if case let .record(r) = previous { return r } else { return nil } }()
        var changed = false
        for (name, value) in fields where old?[name] != value {
            child.runtime.set(name, value)
            changed = true
        }
        if changed { child.updateNow() }
    }
}

extension LoomView {
    public func childView(id: String) -> LoomView? {
        guard let e = element(id: id) else { return nil }
        return (natives[ObjectIdentifier(e)] as? LoomChildDocumentControl)?.child
    }

    func childDocumentsChanged(from old: [String: LoomChildDocument]) {
        if !childDocuments.isEmpty { renderer.nativeKinds.insert(.media) } else if media == nil { renderer.nativeKinds.remove(.media) }
        let names = Set(old.keys).symmetricDifference(childDocuments.keys)
        var affected = false
        runtime.root.forEachDescendant { if $0.kind == .media, names.contains($0.style.image) { affected = true } }
        guard affected, committed else { return }
        renderer.detach(runtime.root)
        update(force: true)
    }

    func makeChildDocumentControl(_ e: Element) -> LoomNativeControl? {
        guard let spec = childDocuments[e.style.image] else { return nil }
        let child = spec.makeView(parentTrust: trust, theme: theme, state: e.style.embedState)
        return LoomChildDocumentControl(child: child, state: e.style.embedState)
    }
}
