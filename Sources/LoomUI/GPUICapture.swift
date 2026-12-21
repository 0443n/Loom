#if DEBUG && os(macOS)
import AppKit
import CoreImage
import Metal
import QuartzCore

public enum LoomHeadless {
    public static let enabled = ProcessInfo.processInfo.environment["LOOM_HEADLESS"] == "1"
    public static let scale: CGFloat = 2
    public static let frame = CGRect(x: 0, y: 0, width: 1080, height: 800)
    private static let device = MTLCreateSystemDefaultDevice()
    private static let queue = device?.makeCommandQueue()

    public static func start() {
        guard enabled else { return }
        LoomFrameClock.assumeVisible = true
        LoomFrameClock.benchRate = 60
    }

    public static func image(of window: NSWindow) -> CGImage? {
        guard let content = window.contentView, let root = content.layer, let native = layers(root) else { return nil }
        let size = root.bounds.size
        let surface = LoomGPUIHost.surface(for: window)?.showsFrames == true ? mirrored(root) : nil
        if LoomGPUIHost.enabled, surface == nil { return nil }
        let bounds = CGRect(origin: .zero, size: size)
        let frame = CGRect(x: 0, y: 0, width: window.frame.width, height: max(window.frame.height, size.height))
        return LoomRaster.image(in: frame, scale: scale, flipped: false, space: LoomRasterSpace.sRGB) { context in
            context.setFillColor(window.backgroundColor.cgColor)
            context.fill(frame)
            if let surface { context.draw(surface, in: bounds) }
            context.draw(native, in: bounds)
        }
    }

    private static func pixels(_ size: CGSize) -> (width: Int, height: Int) {
        (Int((size.width * scale).rounded()), Int((size.height * scale).rounded()))
    }

    private static func layers(_ root: CALayer) -> CGImage? {
        let side = pixels(root.bounds.size)
        guard side.width > 0, side.height > 0, let device, let queue, let copy = LoomLayerCopy(root, presentation: true),
              let texture = LoomElementCapture.texture(copy, width: side.width, height: side.height, scale: scale, mipmapped: false, device: device, queue: queue),
              let drained = queue.makeCommandBuffer() else { return nil }
        drained.commit()
        drained.waitUntilCompleted()
        guard let image = CIImage(mtlTexture: texture, options: [.colorSpace: LoomRasterSpace.sRGB]) else { return nil }
        return CIContext(mtlDevice: device).createCGImage(image, from: image.extent, format: .BGRA8, colorSpace: LoomRasterSpace.sRGB)
    }

    private static func mirrored(_ root: CALayer) -> CGImage? {
        let side = pixels(root.bounds.size)
        let frame = GPUIMirror().frame(root: root, size: root.bounds.size, scale: scale, time: CACurrentMediaTime())
        guard let data = LoomGPUIRenderer.call(["render", side.width, side.height, Double(scale), frame.data]) as? Data,
              data.count == side.width * side.height * 4, let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: side.width, height: side.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side.width * 4,
                       space: LoomRasterSpace.sRGB, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
#endif
