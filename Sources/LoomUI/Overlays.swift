import AppKit
import LoomCore

public final class LoomWindowOverlay {
    public let view: LoomView
    public private(set) weak var presenter: LoomView?
    public private(set) var isClosed = false

    init(view: LoomView, presenter: LoomView) {
        self.view = view
        self.presenter = presenter
        view.hostHitTest = { _, _ in nil }
        view.backgroundToken = "clear"
        view.acceptsFocus = false
    }

    func attach() -> Bool {
        guard let presenter, let content = presenter.window?.contentView else { return false }
        view.theme = presenter.theme
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        content.addSubview(view, positioned: .above, relativeTo: nil)
        view.updateNow()
        return true
    }

    public func rect(ofElement id: String, in source: LoomView) -> CGRect? {
        guard let element = source.element(id: id) else { return nil }
        return view.convert(source.rect(of: element), from: source)
    }

    public func syncTheme() {
        if let presenter { view.theme = presenter.theme }
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        view.removeFromSuperview()
        presenter?.windowOverlays.removeAll { $0 === self }
    }
}

extension LoomView {
    @discardableResult
    public func presentWindowOverlay(_ document: Document, initialState: [String: Value] = [:], images: LoomImageSource? = nil,
                                     media: LoomNativeControlFactory? = nil, layers: LoomHostedLayerFactory? = nil,
                                     trust overlayTrust: LoomTrust? = nil) -> LoomWindowOverlay? {
        guard window != nil else { return nil }
        let view = LoomView(document: document, theme: theme, initialState: initialState, images: images, media: media, layers: layers,
                            trust: min(overlayTrust ?? trust, trust))
        let overlay = LoomWindowOverlay(view: view, presenter: self)
        guard overlay.attach() else { return nil }
        windowOverlays.append(overlay)
        return overlay
    }

    func closeWindowOverlays() {
        let overlays = windowOverlays
        windowOverlays.removeAll()
        for overlay in overlays { overlay.close() }
    }
}

public final class LoomOverlayWindow {
    public let window: NSWindow
    public let view: LoomView
    private var borrowed: [Borrowed] = []

    struct Borrowed {
        let view: NSView
        weak var superview: NSView?
        weak var contentWindow: NSWindow?
        let frame: CGRect
        weak var above: NSView?
    }

    public static func spanning(_ rects: [CGRect]) -> CGRect {
        rects.reduce(CGRect.null) { $0.union($1) }.integral
    }

    public init(document: Document, screenFrame: CGRect, level: NSWindow.Level = .normal, theme: LoomTheme = .light,
                initialState: [String: Value] = [:], images: LoomImageSource? = nil, media: LoomNativeControlFactory? = nil,
                layers: LoomHostedLayerFactory? = nil, trust: LoomTrust = .user) {
        window = NSWindow(contentRect: screenFrame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = level
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        view = LoomView(document: document, theme: theme, initialState: initialState, frame: CGRect(origin: .zero, size: screenFrame.size),
                        images: images, media: media, layers: layers, trust: trust)
        view.hostHitTest = { _, _ in nil }
        view.backgroundToken = "clear"
        view.acceptsFocus = false
        view.autoresizingMask = [.width, .height]
        window.contentView = view
    }

    public func show(above target: NSWindow?) {
        if let target {
            window.level = target.level
            window.order(.above, relativeTo: target.windowNumber)
        } else {
            window.orderFrontRegardless()
        }
        view.updateNow()
    }

    public func rect(fromScreen rect: CGRect) -> CGRect {
        view.convert(window.convertFromScreen(rect), from: nil)
    }

    public func rect(ofElement id: String) -> CGRect? {
        view.element(id: id).map { view.rect(of: $0) }
    }

    public func borrow(_ hosted: NSView, at frame: CGRect) {
        if !borrowed.contains(where: { $0.view === hosted }) {
            let siblings = hosted.superview?.subviews ?? []
            let index = siblings.firstIndex { $0 === hosted }
            let below = index.flatMap { $0 > 0 ? siblings[$0 - 1] : nil }
            let contentWindow = hosted.window.flatMap { $0.contentView === hosted ? $0 : nil }
            borrowed.append(Borrowed(view: hosted, superview: hosted.superview, contentWindow: contentWindow, frame: hosted.frame, above: below))
            if let contentWindow {
                let placeholder = NSView(frame: hosted.frame)
                placeholder.autoresizingMask = hosted.autoresizingMask
                contentWindow.contentView = placeholder
            }
        }
        if hosted.superview !== view { view.addSubview(hosted, positioned: .above, relativeTo: nil) }
        hosted.frame = frame
    }

    public func giveBack(_ hosted: NSView) {
        guard let index = borrowed.firstIndex(where: { $0.view === hosted }) else { return }
        let record = borrowed.remove(at: index)
        if let contentWindow = record.contentWindow {
            hosted.removeFromSuperview()
            contentWindow.contentView = hosted
            return
        }
        guard let home = record.superview else {
            hosted.removeFromSuperview()
            return
        }
        if let above = record.above, above.superview === home {
            home.addSubview(hosted, positioned: .above, relativeTo: above)
        } else {
            home.addSubview(hosted, positioned: .below, relativeTo: nil)
        }
        hosted.frame = record.frame
    }

    public func close() {
        for record in borrowed.reversed() { giveBack(record.view) }
        window.orderOut(nil)
        window.contentView = nil
    }
}

public final class LoomSnapshotImages: LoomImageSource {
    private var images: [String: CGImage] = [:]
    public var fallback: LoomImageSource?

    public init(fallback: LoomImageSource? = nil) {
        self.fallback = fallback
    }

    public func set(_ image: CGImage?, for name: String) {
        images[name] = image
    }

    public func handles(_ name: String) -> Bool {
        images[name] != nil || fallback?.handles(name) == true
    }

    public func loadImage(_ name: String, size: CGSize, scale: CGFloat, update: @escaping (CGImage?, Bool) -> Void) -> LoomImageRequest? {
        if let image = images[name] {
            update(image, false)
            return nil
        }
        return fallback?.loadImage(name, size: size, scale: scale, update: update)
    }

    public static func capture(_ view: NSView, maximumPointSize: CGFloat? = nil, scale requestedScale: CGFloat? = nil) -> CGImage? {
        let size = view.bounds.size
        guard size.width >= 1, size.height >= 1 else { return nil }
        let fit = maximumPointSize.map { min(1, $0 / max(size.width, size.height)) } ?? 1
        let scale = max(1, requestedScale ?? view.window?.backingScaleFactor ?? 2) * fit
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, width * height <= 4096 * 4096, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        if let layer = view.layer {
            if layer.contentsAreFlipped() || view.isFlipped {
                context.translateBy(x: 0, y: CGFloat(height))
                context.scaleBy(x: 1, y: -1)
            }
            context.scaleBy(x: scale, y: scale)
            layer.render(in: context)
        } else {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let image = rep.cgImage else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return context.makeImage()
    }
}
