import CoreGraphics
import Foundation
import QuartzCore
import LoomCore

enum LoomSoftwarePasses {
    static let queue = DispatchQueue(label: "loom.shader.software", qos: .userInitiated)
    static let maxPixels = 4096 * 4096
    static let maxSigma: Float = 16

    static func accepts(_ value: Value, name: String) -> Bool {
        guard name == "identity", case let .record(fields) = value else { return false }
        guard fields["textures"] == nil || fields["textures"] == .null,
              fields["instances"] == nil || fields["instances"] == .null,
              fields["fill"]?.isTruthy != true, fields["animated"]?.isTruthy != true,
              case let .list(passes)? = fields["passes"], !passes.isEmpty else { return false }
        return passes.allSatisfy { pass in
            guard case let .record(pass) = pass else { return false }
            return pass["blur"] != nil && pass["shader"] == nil
        }
    }

    static func supports(name: String, passes: [LoomShaderPass]) -> Bool {
        name == "identity" && !passes.isEmpty && passes.allSatisfy { $0.name == nil }
    }

    static func capture(_ layer: CALayer, width: Int, height: Int, scale: CGFloat) -> CGImage? {
        guard width > 0, height > 0, width * height <= maxPixels,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: LoomRasterSpace.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        let origin = layer.bounds.origin
        ctx.translateBy(x: -origin.x, y: -origin.y)
        layer.render(in: ctx)
        return ctx.makeImage()
    }

    struct Bitmap {
        var width: Int
        var height: Int
        var pixels: [Float]
    }

    static func bitmap(_ image: CGImage) -> Bitmap? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width * height <= maxPixels else { return nil }
        let rowBytes = width * 4
        let readable = image.bitsPerComponent == 8 && image.bitsPerPixel == 32 && image.bytesPerRow >= rowBytes
            && image.alphaInfo == .premultipliedLast && image.bitmapInfo.intersection(.byteOrderMask).isEmpty
        let source: CGImage
        if readable {
            source = image
        } else {
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: rowBytes,
                                      space: LoomRasterSpace.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.setBlendMode(.copy)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let drawn = ctx.makeImage() else { return nil }
            source = drawn
        }
        guard let data = source.dataProvider?.data as Data? else { return nil }
        let bytes = [UInt8](data)
        let stride = source.bytesPerRow
        guard bytes.count >= stride * (height - 1) + rowBytes else { return nil }
        var pixels = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let row = y * stride
            let out = y * rowBytes
            for i in 0..<rowBytes { pixels[out + i] = Float(bytes[row + i]) / 255 }
        }
        return Bitmap(width: width, height: height, pixels: pixels)
    }

    static func image(_ bitmap: Bitmap) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: bitmap.pixels.count)
        for i in bytes.indices { bytes[i] = UInt8(max(0, min(255, (bitmap.pixels[i] * 255).rounded()))) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: bitmap.width, height: bitmap.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bitmap.width * 4,
                       space: LoomRasterSpace.sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static func apply(_ passes: [LoomShaderPass], to image: CGImage, size: CGSize, scale: CGFloat) -> CGImage? {
        let largest = passes.map { max($0.radius, $0.radiusY) }.max() ?? 0
        var factor = 1
        while largest * Float(scale) / Float(factor) > maxSigma, image.width / (factor * 2) >= 2, image.height / (factor * 2) >= 2 { factor *= 2 }
        guard let reduced = factor == 1 ? image : downscale(image, width: image.width / factor, height: image.height / factor),
              var bitmap = bitmap(reduced) else { return nil }
        for pass in passes {
            guard pass.name == nil else { return nil }
            blur(&bitmap, pass: pass, size: size, scale: scale)
        }
        return self.image(bitmap)
    }

    static func downscale(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: LoomRasterSpace.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    static func blur(_ bitmap: inout Bitmap, pass: LoomShaderPass, size: CGSize, scale: CGFloat) {
        let sigmaX = pass.radius * Float(scale) * Float(bitmap.width) / Float(max(1, (size.width * scale).rounded(.up)))
        let sigmaY = pass.radiusY * Float(scale) * Float(bitmap.height) / Float(max(1, (size.height * scale).rounded(.up)))
        let within = LoomShaderChain.normalizedWithin(pass.within, size: size)
        guard max(sigmaX, sigmaY) > 0.01 || within != nil else { return }
        if pass.linearLight { toLinear(&bitmap) }
        if let within { extend(&bitmap, within: within) }
        convolve(&bitmap, horizontal: true, kernel: kernel(sigma: sigmaX), extendsEdges: pass.extendsEdges)
        convolve(&bitmap, horizontal: false, kernel: kernel(sigma: sigmaY), extendsEdges: pass.extendsEdges)
        if pass.linearLight { toGamma(&bitmap) }
    }

    static func kernel(sigma: Float) -> [Float] {
        guard sigma > 0.01 else { return [1] }
        let reach = max(1, Int((sigma * 3).rounded(.up)))
        var weights = [Float](repeating: 0, count: reach * 2 + 1)
        var total: Float = 0
        for k in -reach...reach {
            let w = Float(exp(-Double(k * k) / Double(2 * sigma * sigma)))
            weights[k + reach] = w
            total += w
        }
        return weights.map { $0 / total }
    }

    static func extend(_ bitmap: inout Bitmap, within: SIMD4<Float>) {
        let w = bitmap.width, h = bitmap.height
        let minX = max(0, min(w - 1, Int((within.x * Float(w)).rounded())))
        let minY = max(0, min(h - 1, Int((within.y * Float(h)).rounded())))
        let maxX = max(minX, min(w - 1, Int((within.z * Float(w) - 0.5).rounded(.down))))
        let maxY = max(minY, min(h - 1, Int((within.w * Float(h) - 0.5).rounded(.down))))
        let source = bitmap.pixels
        var out = [Float](repeating: 0, count: source.count)
        for y in 0..<h {
            let sy = max(minY, min(maxY, y))
            for x in 0..<w {
                let sx = max(minX, min(maxX, x))
                let from = (sy * w + sx) * 4, to = (y * w + x) * 4
                out[to] = source[from]
                out[to + 1] = source[from + 1]
                out[to + 2] = source[from + 2]
                out[to + 3] = source[from + 3]
            }
        }
        bitmap.pixels = out
    }

    static func convolve(_ bitmap: inout Bitmap, horizontal: Bool, kernel: [Float], extendsEdges: Bool) {
        guard kernel.count > 1 else { return }
        let w = bitmap.width, h = bitmap.height
        let reach = kernel.count / 2
        let source = bitmap.pixels
        var out = [Float](repeating: 0, count: source.count)
        let lines = horizontal ? h : w
        let length = horizontal ? w : h
        let along = horizontal ? 4 : w * 4
        let across = horizontal ? w * 4 : 4
        for line in 0..<lines {
            let base = line * across
            for i in 0..<length {
                var r: Float = 0, g: Float = 0, b: Float = 0, a: Float = 0
                for k in 0..<kernel.count {
                    var j = i + k - reach
                    if j < 0 || j >= length {
                        guard extendsEdges else { continue }
                        j = max(0, min(length - 1, j))
                    }
                    let p = base + j * along
                    let weight = kernel[k]
                    r += source[p] * weight
                    g += source[p + 1] * weight
                    b += source[p + 2] * weight
                    a += source[p + 3] * weight
                }
                let o = base + i * along
                out[o] = r
                out[o + 1] = g
                out[o + 2] = b
                out[o + 3] = a
            }
        }
        bitmap.pixels = out
    }

    static func toLinear(_ bitmap: inout Bitmap) {
        var i = 0
        while i < bitmap.pixels.count {
            let a = bitmap.pixels[i + 3]
            if a > 0 {
                for c in 0..<3 { bitmap.pixels[i + c] = linear(min(1, bitmap.pixels[i + c] / a)) * a }
            }
            i += 4
        }
    }

    static func toGamma(_ bitmap: inout Bitmap) {
        var i = 0
        while i < bitmap.pixels.count {
            let a = bitmap.pixels[i + 3]
            if a > 0 {
                for c in 0..<3 { bitmap.pixels[i + c] = gamma(max(0, min(1, bitmap.pixels[i + c] / a))) * a }
            }
            i += 4
        }
    }

    static func linear(_ c: Float) -> Float {
        c <= 0.04045 ? c / 12.92 : Float(pow(Double((c + 0.055) / 1.055), 2.4))
    }

    static func gamma(_ c: Float) -> Float {
        c <= 0.0031308 ? c * 12.92 : Float(1.055 * pow(Double(c), 1 / 2.4) - 0.055)
    }
}

final class LoomSoftwarePassWork {
    private let lock = NSLock()
    private var latest = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        latest += 1
        return latest
    }

    func isLatest(_ generation: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return latest == generation
    }
}
