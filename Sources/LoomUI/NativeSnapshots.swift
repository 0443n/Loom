import AppKit
import LoomCore

public struct LoomElementSnapshot {
    public let image: CGImage?
    public let rect: CGRect
    public let scale: CGFloat

    public init(image: CGImage?, rect: CGRect, scale: CGFloat) {
        self.image = image
        self.rect = rect
        self.scale = scale
    }
}

public protocol LoomNativeSnapshotControl: LoomNativeControl {
    func snapshotChanged(_ snapshot: LoomElementSnapshot?)
}

final class LoomNativeSnapshotState {
    static let live = NSHashTable<LoomNativeSnapshotState>.weakObjects()
    weak var control: LoomNativeControl?
    weak var view: LoomView?
    weak var media: Element?
    var signature: Int?
    var delivered = false
    var scheduled = false
    var cancelFrames: (() -> Void)?

    init(control: LoomNativeControl) {
        self.control = control
        LoomNativeSnapshotState.live.add(self)
    }

    static func contentsChanged() {
        guard live.count > 0 else { return }
        for state in live.allObjects {
            guard let view = state.view, let media = state.media, let control = state.control else { continue }
            view.scheduleNativeSnapshot(state, control: control, media: media)
        }
    }

    deinit {
        cancelFrames?()
    }
}

struct LoomSnapshotRequest {
    let ids: [String]
    let padding: CGFloat

    init?(_ value: Value) {
        switch value {
        case let .record(r):
            switch r["ids"] {
            case let .list(items)?: ids = items.compactMap(\.asString)
            case let .string(id)?: ids = [id]
            default: return nil
            }
            padding = CGFloat(max(0, r["padding"]?.asDouble ?? 0))
        case let .list(items):
            ids = items.compactMap(\.asString)
            padding = 0
        case let .string(id):
            ids = [id]
            padding = 0
        default:
            return nil
        }
        if ids.isEmpty { return nil }
    }
}

extension LoomView {
    func syncNativeSnapshot(_ control: LoomNativeControl, _ e: Element, id: ObjectIdentifier) {
        guard let consumer = control as? LoomNativeSnapshotControl else { return }
        guard let request = LoomSnapshotRequest(e.style.snapshotSource) else {
            if let state = nativeSnapshots.removeValue(forKey: id), state.delivered { consumer.snapshotChanged(nil) }
            return
        }
        let state: LoomNativeSnapshotState
        if let existing = nativeSnapshots[id], existing.control === control {
            state = existing
        } else {
            state = LoomNativeSnapshotState(control: control)
            nativeSnapshots[id] = state
        }
        state.view = self
        state.media = e
        #if DEBUG || LOOM_TEST_CLOCK
        if frameClock?.manual == true {
            captureNativeSnapshot(state, consumer: consumer, media: e, request: request)
            return
        }
        #endif
        scheduleNativeSnapshot(state, control: control, media: e)
    }

    func scheduleNativeSnapshot(_ state: LoomNativeSnapshotState, control: LoomNativeControl, media e: Element) {
        guard !state.scheduled else { return }
        state.scheduled = true
        DispatchQueue.main.async { [weak self, weak state, weak e] in
            guard let self, let state else { return }
            state.scheduled = false
            guard let e, let consumer = state.control as? LoomNativeSnapshotControl,
                  let request = LoomSnapshotRequest(e.style.snapshotSource) else { return }
            self.captureNativeSnapshot(state, consumer: consumer, media: e, request: request)
        }
    }

    func dropNativeSnapshot(_ id: ObjectIdentifier) {
        guard !nativeSnapshots.isEmpty else { return }
        nativeSnapshots[id] = nil
    }

    private static func capturable(_ element: Element, media: Element) -> Bool {
        if element === media || element.style.preventsCapture { return false }
        return element.children.allSatisfy { capturable($0, media: media) }
    }

    private static func shown(_ element: Element) -> Bool {
        var ancestor: Element? = element
        while let item = ancestor {
            if item.style.hidden || item.style.preventsCapture { return false }
            ancestor = item.parent
        }
        return true
    }

    private func captureNativeSnapshot(_ state: LoomNativeSnapshotState, consumer: LoomNativeSnapshotControl, media: Element, request: LoomSnapshotRequest) {
        let mediaRect = rect(of: media)
        var sources: [(CALayer, CGRect)] = []
        var signature = Hasher()
        var active = false
        var playing = false
        for id in request.ids {
            guard let element = element(id: id), let layer = element.renderObject as? CALayer,
                  LoomView.capturable(element, media: media), LoomView.shown(element) else { continue }
            let frame = rect(of: element)
            guard frame.width > 0, frame.height > 0 else { continue }
            LoomShaderTextures.hash(layer, into: &signature, active: &active, playing: &playing)
            signature.combine(frame.minX)
            signature.combine(frame.minY)
            signature.combine(frame.width)
            signature.combine(frame.height)
            sources.append((active ? (layer.presentation() ?? layer) : layer, frame))
        }
        let scale = max(1, renderer.scale)
        signature.combine(scale)
        signature.combine(mediaRect.minX)
        signature.combine(mediaRect.minY)
        signature.combine(request.padding)
        let moving = active || playing
        if moving { signature.combine(frameClock?.frameTarget ?? CACurrentMediaTime()) }
        if moving, state.cancelFrames == nil {
            state.cancelFrames = loomFrames(maxFps: 60) { [weak self, weak state, weak media] _ in
                guard let self, let state, let media, let consumer = state.control as? LoomNativeSnapshotControl,
                      let request = LoomSnapshotRequest(media.style.snapshotSource) else { return }
                self.captureNativeSnapshot(state, consumer: consumer, media: media, request: request)
            }
        } else if !moving, let cancel = state.cancelFrames {
            state.cancelFrames = nil
            cancel()
        }
        let key = signature.finalize()
        guard state.signature != key else { return }
        state.signature = key
        guard !sources.isEmpty else {
            state.delivered = true
            consumer.snapshotChanged(nil)
            return
        }
        let union = sources.reduce(CGRect.null) { $0.union($1.1) }.insetBy(dx: -request.padding, dy: -request.padding)
        let snapshot = LoomView.renderSnapshot(sources, union: union, scale: scale)
        state.delivered = true
        consumer.snapshotChanged(LoomElementSnapshot(image: snapshot, rect: union.offsetBy(dx: -mediaRect.minX, dy: -mediaRect.minY), scale: scale))
    }

    static func renderSnapshot(_ sources: [(CALayer, CGRect)], union: CGRect, scale: CGFloat) -> CGImage? {
        let w = ceil(union.width * scale), h = ceil(union.height * scale)
        guard let width = Int(exactly: w), let height = Int(exactly: h), LoomShaderTextureSpec.valid(width, height),
              let ctx = LoomShaderState.context(width, height) else { return nil }
        for (layer, frame) in sources {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: scale, y: -scale)
            ctx.translateBy(x: frame.minX - union.minX, y: frame.minY - union.minY)
            ctx.scaleBy(x: frame.width / max(1, layer.bounds.width), y: frame.height / max(1, layer.bounds.height))
            ctx.translateBy(x: -layer.bounds.minX, y: -layer.bounds.minY)
            layer.render(in: ctx)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }
}

public protocol LoomBackgroundColorView: AnyObject {
    var backgroundColor: NSColor { get set }
}

public extension NSView {
    var snapshot: NSImage {
        snapshot(in: bounds) ?? NSImage()
    }

    func snapshotBitmap(in region: CGRect) -> NSBitmapImageRep? {
        guard let rep = bitmapImageRepForCachingDisplay(in: region) else { return nil }
        cacheDisplay(in: region, to: rep)
        return rep
    }

    func snapshot(in region: CGRect) -> NSImage? {
        guard let rep = snapshotBitmap(in: region) else { return nil }
        let image = NSImage(size: region.size)
        image.addRepresentation(rep)
        return image
    }

    func snapshotLayers() -> CGImage? {
        guard let layer else { return nil }
        let scale = backingScaleFactor
        let size = CGSize(width: (bounds.width * scale).rounded() / scale, height: (bounds.height * scale).rounded() / scale)
        return LoomRaster.image(in: CGRect(origin: .zero, size: size), scale: scale) { context in
            displayLayersForSnapshot()
            layer.render(in: context)
        }
    }

    private func displayLayersForSnapshot() {
        layer?.setNeedsDisplay()
        layer?.displayIfNeeded()
        subviews.forEach { $0.displayLayersForSnapshot() }
    }

    var backingScaleFactor: CGFloat {
        window == nil ? System.backingScale : convertToBacking(CGSize(width: 1, height: 1)).width
    }

    var background: NSColor {
        get {
            if let view = self as? LoomBackgroundColorView {
                return view.backgroundColor
            }
            if let backgroundColor = layer?.backgroundColor {
                return NSColor(cgColor: backgroundColor) ?? .white
            }
            return .white
        }
        set {
            if let view = self as? LoomBackgroundColorView {
                view.backgroundColor = newValue
            } else {
                layer?.backgroundColor = newValue.cgColor
            }
        }
    }
}
