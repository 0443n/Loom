import AppKit
import LoomNavigation

public final class LoomModalMorph {
    public static let allCorners = LoomModalTransition.allCorners

    public static var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    public static var durationScale: () -> Double = { 1 }

    private static let settings = LoomModalTransition.Settings(
        reduceMotion: { LoomModalMorph.reduceMotion() },
        durationScale: { LoomModalMorph.durationScale() },
        snapshot: snapshotImage,
        configureMask: { $0.actions = ["position": NSNull(), "bounds": NSNull(), "path": NSNull()] },
        prepareViews: LoomModalView.prepare,
        makeDelegate: LoomRevealDelegate.init
    )

    private let transition: LoomModalTransition

    private init(_ transition: LoomModalTransition) {
        self.transition = transition
    }

    var isOpening: Bool { transition.isOpening }
    var presentedOpeningFrame: NSRect? { transition.presentedOpeningFrame }

    @discardableResult
    public static func open(host: NSView, realView: NSView?, liveContent: NSView?, restoreLiveContent: ((NSView) -> Void)? = nil, controlImage: CGImage?, modalImage: CGImage?, backgroundColor: CGColor?, borderWidth: CGFloat = 0, borderColor: CGColor? = nil, cornerRadius: CGFloat, controlCornerRadius: CGFloat, controlCorners: CACornerMask = LoomModalMorph.allCorners, from controlRect: NSRect, to modalRect: NSRect, completion: @escaping () -> Void) -> LoomModalMorph? {
        LoomModalTransition.open(host: host, realView: realView, liveContent: liveContent, restoreLiveContent: restoreLiveContent,
                                 controlImage: controlImage, modalImage: modalImage, backgroundColor: backgroundColor,
                                 borderWidth: borderWidth, borderColor: borderColor, cornerRadius: cornerRadius,
                                 controlCornerRadius: controlCornerRadius, controlCorners: controlCorners,
                                 from: controlRect, to: modalRect, settings: settings, completion: completion).map(LoomModalMorph.init)
    }

    @discardableResult
    public static func close(host: NSView, realView: NSView?, liveContent: NSView?, restoreLiveContent: ((NSView) -> Void)? = nil, controlImage: CGImage?, modalImage: CGImage?, backgroundColor: CGColor?, borderWidth: CGFloat = 0, borderColor: CGColor? = nil, cornerRadius: CGFloat, controlCornerRadius: CGFloat, controlCorners: CACornerMask = LoomModalMorph.allCorners, to controlRect: NSRect, from modalRect: NSRect, liveControl: (layer: CALayer, host: NSView)? = nil, startingFrame: NSRect? = nil, completion: @escaping () -> Void) -> LoomModalMorph? {
        LoomModalTransition.close(host: host, realView: realView, liveContent: liveContent, restoreLiveContent: restoreLiveContent,
                                 controlImage: controlImage, modalImage: modalImage, backgroundColor: backgroundColor,
                                 borderWidth: borderWidth, borderColor: borderColor, cornerRadius: cornerRadius,
                                 controlCornerRadius: controlCornerRadius, controlCorners: controlCorners,
                                 to: controlRect, from: modalRect, liveControl: liveControl, startingFrame: startingFrame, settings: settings, completion: completion).map(LoomModalMorph.init)
    }

    func retarget(to modal: NSRect, contentSize: CGSize) {
        transition.retarget(to: modal, contentSize: contentSize)
    }

    static func displayedBounds(_ view: NSView) -> NSRect {
        LoomModalTransition.displayedBounds(view)
    }

    public static func controlImage(_ view: NSView) -> CGImage? {
        guard let window = view.window, view.bounds.width >= 1, view.bounds.height >= 1 else {
            return nil
        }
        if view.subviews.isEmpty, let contents = view.layer?.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
            return (contents as! CGImage)
        }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
            return nil
        }
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let create = unsafeBitCast(symbol, to: Fn.self)
        let ns = window.convertToScreen(view.convert(displayedBounds(view), to: nil))
        let primaryHeight = NSScreen.screens.first?.frame.height ?? ns.maxY
        let cg = CGRect(x: ns.minX, y: primaryHeight - ns.maxY, width: ns.width, height: ns.height)
        guard let image = create(cg, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue(), image.width > 0 else {
            return nil
        }
        return image
    }

    public static func controlImage(_ view: NSView, rect: NSRect) -> CGImage? {
        guard let window = view.window, rect.width >= 1, rect.height >= 1 else {
            return nil
        }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else {
            return nil
        }
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let create = unsafeBitCast(symbol, to: Fn.self)
        let ns = window.convertToScreen(view.convert(rect, to: nil))
        let primaryHeight = NSScreen.screens.first?.frame.height ?? ns.maxY
        let cg = CGRect(x: ns.minX, y: primaryHeight - ns.maxY, width: ns.width, height: ns.height)
        guard let image = create(cg, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue(), image.width > 0 else {
            return nil
        }
        return image
    }

    public static func snapshotImage(_ view: NSView) -> CGImage? {
        guard view.bounds.width >= 1, view.bounds.height >= 1 else {
            return nil
        }
        view.layoutSubtreeIfNeeded()
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            if let image = rep.cgImage, !isMostlyBlank(image) {
                return image
            }
        }
        return renderToImage(view)
    }

    private static func renderToImage(_ view: NSView) -> CGImage? {
        guard let layer = view.layer else {
            return nil
        }
        let scale = view.window?.backingScaleFactor ?? 2
        let width = Int((view.bounds.width * scale).rounded())
        let height = Int((view.bounds.height * scale).rounded())
        guard width > 0, height > 0, let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        forceLayerDisplay(view)
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        layer.render(in: ctx)
        return ctx.makeImage()
    }

    private static func forceLayerDisplay(_ view: NSView) {
        view.layer?.setNeedsDisplay()
        view.layer?.displayIfNeeded()
        for subview in view.subviews {
            forceLayerDisplay(subview)
        }
    }

    private static func isMostlyBlank(_ image: CGImage) -> Bool {
        let side = 8
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return false
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else {
            return false
        }
        let ptr = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var maxAlpha: UInt8 = 0
        for pixel in 0 ..< (side * side) {
            maxAlpha = max(maxAlpha, ptr[pixel * 4 + 3])
        }
        return maxAlpha < 8
    }

    public func cancel() {
        transition.cancel()
    }
}
