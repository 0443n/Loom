import AppKit
import LoomCore

extension LoomView {
    public func renderedImage(of rect: CGRect, scale: CGFloat) -> CGImage? {
        guard let root = layer, rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite, scale.isFinite, scale > 0 else { return nil }
        let width = Int((rect.width * scale).rounded(.up))
        let height = Int((rect.height * scale).rounded(.up))
        guard width <= 8192, height <= 8192,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        if isFlipped {
            context.translateBy(x: 0, y: rect.height)
            context.scaleBy(x: 1, y: -1)
        }
        context.translateBy(x: -rect.minX, y: -rect.minY)
        root.render(in: context)
        return context.makeImage()
    }

    public func renderedImage(ofElement id: String, scale: CGFloat) -> (image: CGImage, frame: CGRect)? {
        guard let element = element(id: id) else { return nil }
        let frame = rect(of: element)
        guard let image = renderedImage(of: frame, scale: scale) else { return nil }
        return (image, frame)
    }
}
