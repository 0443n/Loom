#if LOOM_PORTABLE
import Foundation
import LoomCore

public enum LoomBitmap {
    public static func rowBytes(_ width: Int, bytesPerPixel: Int = 4) -> Int { LoomBitmapPlan.rowBytes(width, bytesPerPixel: bytesPerPixel) }

    public static func image(_ pixels: [UInt8], width: Int, height: Int, bytesPerRow: Int, space: LoomColorSpace) -> LoomPixelImage? {
        guard LoomBitmapPlan.holds(pixels.count, width: width, height: height, bytesPerRow: bytesPerRow) else { return nil }
        return LoomPixelGrid(width: width, height: height, bytesPerRow: bytesPerRow, pixels: pixels).image
    }

    public static func packedRows(_ image: LoomPixelImage) -> [UInt8]? {
        let row = image.width * 4
        guard let (bytesPerRow, pixels) = image.bgraPixels(space: LoomRasterSpace.sRGB) else { return nil }
        return bytesPerRow == row && pixels.count == row * image.height ? pixels : (0..<image.height).flatMap { pixels[$0 * bytesPerRow..<$0 * bytesPerRow + row] }
    }
}

public func convertPixelsToDisplayColorSpace(source: [UInt8], destination: inout [UInt8], width: Int, height: Int, bytesPerRow: Int, target: DisplayColorTarget = .window) -> LoomColorSpace? { nil }
#endif
