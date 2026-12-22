import Foundation
#if canImport(CoreGraphics)
import CoreGraphics

public typealias LoomColor = CGColor
public typealias LoomPixelImage = CGImage
public typealias LoomColorSpace = CGColorSpace
#else
public final class LoomColorSpace {
    public static let sRGB = "kCGColorSpaceSRGB"
    public let name: String

    public init?(name: String) { self.name = name }
}

public final class LoomPixelImage {
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    public let pixels: [UInt8]

    public init?(width: Int, height: Int, bytesPerRow: Int, pixels: [UInt8]) {
        guard width > 0, height > 0, bytesPerRow >= width * 4, pixels.count >= bytesPerRow * height else { return nil }
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.pixels = pixels
    }
}
#endif

public extension LoomPixelImage {
    var pixelSize: CGSize { CGSize(width: CGFloat(width), height: CGFloat(height)) }
    func pointSize(scale: CGFloat) -> CGSize {
        let divisor = scale > 0 ? scale : 1
        return CGSize(width: CGFloat(width) / divisor, height: CGFloat(height) / divisor)
    }
}
