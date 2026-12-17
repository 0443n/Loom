import AppKit
import LoomCore

enum LoomLinearGray {
    private static let linear: [Float] = (0 ..< 256).map { decode(Float($0) / 255) }

    static func decode(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
    static func encode(_ v: Float) -> Float { v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055 }

    static func image(_ image: CGImage) -> CGImage {
        guard let bitmap = LoomBitmap(width: image.width, height: image.height, space: LoomRasterSpace.sRGB) else { return image }
        bitmap.context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let drawn = bitmap.makeImage(), let source = drawn.dataProvider?.data else { return image }
        var bytes = [UInt8](source as Data)
        let row = drawn.bytesPerRow
        guard bytes.count >= row * (drawn.height - 1) + drawn.width * 4 else { return image }
        var last: (b: UInt8, g: UInt8, r: UInt8, a: UInt8, gray: UInt8) = (0, 0, 0, 0, 0)
        for y in 0 ..< drawn.height {
            for x in 0 ..< drawn.width {
                let i = y * row + x * 4
                let b = bytes[i], g = bytes[i + 1], r = bytes[i + 2], a = bytes[i + 3]
                if a == 0 || (r == g && g == b) { continue }
                if (b, g, r, a) != (last.b, last.g, last.r, last.a) { last = (b, g, r, a, gray(r, g, b, a)) }
                bytes[i] = last.gray
                bytes[i + 1] = last.gray
                bytes[i + 2] = last.gray
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return image }
        return CGImage(width: drawn.width, height: drawn.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: LoomRasterSpace.sRGB,
                       bitmapInfo: CGBitmapInfo(rawValue: LoomBitmap.bgra), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? image
    }

    private static func gray(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> UInt8 {
        func light(_ v: UInt8) -> Float { a == 255 ? linear[Int(v)] : decode(min(1, Float(v) / Float(a))) }
        let y = 0.2225 * light(r) + 0.7169 * light(g) + 0.0606 * light(b)
        return UInt8(max(0, min(Float(a), (encode(y) * Float(a)).rounded())))
    }
}
