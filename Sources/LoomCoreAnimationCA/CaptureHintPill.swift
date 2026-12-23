import AppKit

public final class LoomCaptureHintPill {
    public static var visibleDuration: TimeInterval = 2.5
    public let layer = CALayer()
    private let label = CALayer()
    private var hideWork: DispatchWorkItem?
    private var rendered: (text: String, scale: CGFloat, color: CGColor)?

    public init() {
        layer.zPosition = 10_000
        layer.masksToBounds = true
        layer.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        label.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        layer.addSublayer(label)
    }

    public var isShown: Bool { layer.superlayer != nil }

    public func show(_ text: String, ink: CGColor, size measured: CGSize, in host: CALayer, placedIn reference: CALayer, width: CGFloat, top: CGFloat, scale: CGFloat, fill: CGColor, draw: () -> Void) {
        let size = CGSize(width: ceil(measured.width), height: ceil(measured.height))
        render(text, size: size, scale: scale, ink: ink, draw: draw)
        let height = ceil(size.height) + 10
        let pillWidth = min(width - 16, ceil(size.width) + 24)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = fill
        layer.cornerRadius = height / 2
        layer.frame = host.convert(CGRect(x: floor((width - pillWidth) / 2), y: top + 10, width: pillWidth, height: height), from: reference)
        label.frame = CGRect(x: floor((pillWidth - size.width) / 2), y: floor((height - size.height) / 2), width: size.width, height: size.height)
        if layer.superlayer !== host { host.addSublayer(layer) }
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? 0
        fade.toValue = 1
        fade.duration = 0.15
        layer.opacity = 1
        layer.add(fade, forKey: "fade")
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fadeOut() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + LoomCaptureHintPill.visibleDuration, execute: work)
    }

    public func hide() {
        hideWork?.cancel()
        hideWork = nil
        layer.removeAnimation(forKey: "fade")
        layer.removeFromSuperlayer()
    }

    private func fadeOut() {
        hideWork = nil
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.hideWork == nil, self.layer.opacity == 0 else { return }
            self.layer.removeFromSuperlayer()
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.3
        layer.opacity = 0
        layer.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    private func render(_ text: String, size: CGSize, scale: CGFloat, ink: CGColor, draw: () -> Void) {
        if let rendered, rendered.text == text, rendered.scale == scale, rendered.color == ink { return }
        let pixelWidth = max(1, Int(size.width * scale))
        let pixelHeight = max(1, Int(size.height * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        label.contents = context.makeImage()
        label.contentsScale = scale
        rendered = (text, scale, ink)
    }
}
