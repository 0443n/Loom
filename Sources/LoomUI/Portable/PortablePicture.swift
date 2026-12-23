#if LOOM_PORTABLE
import Foundation
import LoomCore
import LoomGeometry

public let deviceColorSpace = LoomRasterSpace.sRGB

public func currentDisplayColorSpace(_ target: DisplayColorTarget = .window) -> LoomColorSpace? { nil }
public func displayIconImage(_ image: LoomPixelImage) -> LoomPixelImage { image }
public func makeDisplayImage(_ image: LoomPixelImage) -> LoomPixelImage { image }

public extension LoomRasterSpace {
    static let sRGB = LoomColorSpace(name: LoomColorSpace.sRGB)!
}

public final class LoomPicture {
    private let pixels: LoomSoftwarePicture
    private let scale: CGFloat
    public let isHighQuality: Bool

    init(_ pixels: LoomSoftwarePicture, scale: CGFloat, isHighQuality: Bool) {
        (self.pixels, self.scale, self.isHighQuality) = (pixels, scale, isHighQuality)
    }

    public func makeImage() -> LoomPixelImage? {
        LoomPixelImage(width: pixels.width, height: pixels.height, bytesPerRow: pixels.bytesPerRow, pixels: pixels.pixels)
    }

    public func displayImage(target: DisplayColorTarget = .window, content: Bool = false) -> LoomPixelImage? { makeImage() }

    public func colorAt(_ point: CGPoint) -> LoomColor {
        guard let offset = LoomBitmapPlan.offset(of: point, scale: scale, width: pixels.width, height: pixels.height, bytesPerRow: pixels.bytesPerRow) else { return .clear }
        func channel(_ index: Int) -> CGFloat { CGFloat(pixels.pixels[offset + index]) / 255 }
        return LoomColor(red: channel(2), green: channel(1), blue: channel(0))
    }
}

public extension LoomPictureDrawing {
    func render() -> LoomPicture? {
        LoomSoftwarePicture(self, grid: { LoomPixelGrid($0) }).map { LoomPicture($0, scale: scale, isHighQuality: isHighQuality) }
    }

    func image() -> LoomPixelImage? { render()?.makeImage() }

    func image(adjusting pixels: (_ pixels: inout [UInt8], _ width: Int, _ height: Int, _ bytesPerRow: Int) -> Void) -> LoomPixelImage? {
        guard let image = image() else { return nil }
        var bytes = image.pixels
        pixels(&bytes, image.width, image.height, image.bytesPerRow)
        return LoomPixelImage(width: image.width, height: image.height, bytesPerRow: image.bytesPerRow, pixels: bytes)
    }

    internal func pixelsOrBlank() -> LoomPixelImage {
        image() ?? LoomPixelImage(width: 1, height: 1, bytesPerRow: 4, pixels: [0, 0, 0, 0])!
    }
}

public extension LoomImageTransform {
    static func tinted(_ image: LoomPixelImage, color: LoomColor, space: LoomColorSpace) -> LoomPixelImage {
        var drawing = LoomPictureDrawing(size: image.pixelSize, space: space)
        drawing.clip(to: drawing.bounds, mask: image)
        drawing.fill(drawing.bounds, color)
        return drawing.pixelsOrBlank()
    }
}

public extension LoomWallpaperGradient {
    static func preview(size: CGSize, colors: [LoomColor], flipVertical: Bool = false) -> LoomPixelImage {
        let values = colors.prefix(4).map { [Float($0.red), Float($0.green), Float($0.blue)] }
        func mesh(_ size: CGSize) -> LoomPixelImage? {
            guard let (width, height) = LoomRuntimeLimits.bitmap(width: max(1, size.width), height: max(1, size.height), scale: 1, rounding: .towardZero) else { return nil }
            let rowBytes = LoomBitmapPlan.rowBytes(width)
            return LoomPixelImage(width: width, height: height, bytesPerRow: rowBytes,
                                  pixels: pixels(width: width, height: height, rowBytes: rowBytes, colors: values, positions: positions(0), flipVertical: flipVertical))
        }
        return mesh(size) ?? mesh(CGSize(width: 1, height: 1))!
    }
}
#endif
