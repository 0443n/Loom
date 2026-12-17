import XCTest
import LoomCore
import LoomCompiler
@testable import LoomUI

final class IconRasterTests: XCTestCase {
    private func vector(_ fill: String = "#000000") throws -> LoomVector {
        try LoomSVG.compile("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"8\" viewBox=\"0 0 10 8\"><rect x=\"1\" y=\"1\" width=\"8\" height=\"6\" fill=\"\(fill)\"/></svg>").vector
    }

    private func alpha(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return pixel[3]
    }

    func testRasterHasBackingPixelSizeAndDrawsTheShape() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector()
        let one = try XCTUnwrap(raster.image(v, scale: 1))
        let two = try XCTUnwrap(raster.image(v, scale: 2))
        XCTAssertEqual([one.width, one.height, two.width, two.height], [10, 8, 20, 16])
        XCTAssertEqual(alpha(one, x: 0, y: 0), 0)
        XCTAssertEqual(alpha(one, x: 5, y: 4), 255)
        XCTAssertEqual(alpha(two, x: 1, y: 1), 0)
        XCTAssertEqual(alpha(two, x: 2, y: 2), 255)
    }

    func testRepeatedRequestsHitTheCacheAndReturnTheSameImage() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector()
        let first = try XCTUnwrap(raster.image(v, scale: 2))
        let again = try XCTUnwrap(raster.image(v, scale: 2))
        XCTAssertTrue(first === again)
        XCTAssertEqual(raster.statistics.hits, 1)
        XCTAssertEqual(raster.statistics.misses, 1)
        _ = raster.image(v, scale: 2, tint: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual(raster.statistics.misses, 2)
        XCTAssertEqual(raster.statistics.count, 2)
    }

    func testCacheStaysWithinItsByteAndCountLimits() throws {
        let raster = LoomIconRaster(byteLimit: 4096, countLimit: 3)
        let v = try vector()
        for scale in 1...6 { _ = raster.image(v, scale: CGFloat(scale)) }
        let stats = raster.statistics
        XCTAssertLessThanOrEqual(stats.count, 3)
        XCTAssertLessThanOrEqual(stats.bytes, 4096)
        raster.removeAll()
        XCTAssertEqual(raster.statistics.count, 0)
        XCTAssertEqual(raster.statistics.bytes, 0)
    }

    func testRejectsEmptyAndHugeSizes() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector()
        XCTAssertNil(raster.image(v, size: CGSize(width: 0, height: 4), scale: 2))
        XCTAssertNil(raster.image(v, size: CGSize(width: 5000, height: 4), scale: 1))
        XCTAssertNil(raster.image(v, scale: 0))
    }

    func testConcurrentRequestsShareOneRaster() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector("#336699")
        let lock = NSLock()
        var images: [CGImage] = []
        DispatchQueue.concurrentPerform(iterations: 16) { _ in
            guard let image = raster.image(v, scale: 2) else { return }
            lock.lock()
            images.append(image)
            lock.unlock()
        }
        XCTAssertEqual(images.count, 16)
        XCTAssertTrue(images.allSatisfy { $0 === images[0] })
        XCTAssertEqual(raster.statistics.misses, 1)
    }
}

final class ImageNamesHookTests: XCTestCase {
    override func tearDown() {
        LoomImageNames.named = { NSImage(named: $0) }
        super.tearDown()
    }

    private func alpha(_ image: CGImage?, x: Int, y: Int) -> UInt8 {
        guard let image, let data = image.dataProvider?.data as Data? else { return 0 }
        return data[y * image.bytesPerRow + x * 4 + 3]
    }

    func testPlainNamesResolveThroughTheHostHook() {
        var asked: [String] = []
        LoomImageNames.named = { name in
            asked.append(name)
            guard name == "Hook_Square" else { return nil }
            return NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
                NSColor.black.setFill()
                rect.fill()
                return true
            }
        }
        let color = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let hooked = ImageLayer.render("Hook_Square", size: CGSize(width: 10, height: 10), color: color, scale: 2, weight: nil)
        let missing = ImageLayer.render("Hook_Missing", size: CGSize(width: 10, height: 10), color: color, scale: 2, weight: nil)
        XCTAssertEqual(asked, ["Hook_Square", "Hook_Missing"])
        XCTAssertEqual(alpha(hooked, x: 0, y: 0), 255)
        XCTAssertEqual(alpha(missing, x: 0, y: 0), 0)
        XCTAssertEqual(alpha(missing, x: 10, y: 10), 255)
    }

    func testSchemeNamesNeverReachTheHook() {
        var asked: [String] = []
        LoomImageNames.named = { asked.append($0); return nil }
        _ = ImageLayer.render("theme:Hook_Square", size: CGSize(width: 10, height: 10), color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), scale: 1, weight: nil)
        _ = ImageLayer.render("../Hook_Square", size: CGSize(width: 10, height: 10), color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), scale: 1, weight: nil)
        XCTAssertEqual(asked, [])
    }
}

final class IconImageTests: XCTestCase {
    private func vector() throws -> LoomVector {
        try LoomSVG.compile("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"8\" viewBox=\"0 0 10 8\"><circle cx=\"5\" cy=\"4\" r=\"3.3\" fill=\"#000000\"/></svg>").vector
    }

    private func drawn(_ image: NSImage, density: CGFloat) -> [UInt8] {
        let size = image.size
        let w = Int(size.width * density), h = Int(size.height * density)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: density, y: density)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = ctx.makeImage()?.dataProvider?.data as Data? else { return [] }
        return [UInt8](data)
    }

    private func cgImage(_ image: NSImage, scale: Int) -> CGImage? {
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: AffineTransform(scale: CGFloat(scale))])
    }

    func testVectorScaledImagesRasterOnDemandAndRedrawAboveTwice() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector()
        let image = try XCTUnwrap(raster.nsImage(v) as? LoomIconImage)
        XCTAssertEqual(image.representations.count, 1)
        XCTAssertTrue(image.representations.first is LoomIconImageRep)
        XCTAssertEqual(image.rasteredScales, [])
        XCTAssertTrue(cgImage(image, scale: 2) === raster.image(v, scale: 2))
        XCTAssertEqual(image.rasteredScales, [2])
        XCTAssertTrue(cgImage(image, scale: 1) === raster.image(v, scale: 1))
        XCTAssertTrue(cgImage(image, scale: 2) === cgImage(image, scale: 2))
        XCTAssertEqual(image.rasteredScales, [1, 2])
        XCTAssertEqual(image.representations.count, 3)
        let thrice = try XCTUnwrap(raster.image(v, scale: 3))
        let padded = [UInt8](try XCTUnwrap(thrice.dataProvider?.data as Data?))
        let expected = (0..<thrice.height).flatMap { row in padded[row * thrice.bytesPerRow..<row * thrice.bytesPerRow + thrice.width * 4] }
        let fresh = try XCTUnwrap(raster.nsImage(v))
        let redrawn = drawn(fresh, density: 3)
        XCTAssertEqual(redrawn.count, expected.count)
        XCTAssertLessThanOrEqual(zip(redrawn, expected).map { abs(Int($0) - Int($1)) }.max() ?? 255, 2)
        XCTAssertEqual((fresh as? LoomIconImage)?.rasteredScales, [2])
        let copy = try XCTUnwrap(image.copy() as? LoomIconImage)
        XCTAssertEqual(copy.rasteredScales, [1, 2])
        XCTAssertEqual(drawn(copy, density: 3), drawn(image, density: 3))
    }

    func testDrawingRastersOnlyTheScaleItNeeds() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector()
        let retina = try XCTUnwrap(raster.nsImage(v) as? LoomIconImage)
        _ = drawn(retina, density: 2)
        XCTAssertEqual(retina.rasteredScales, [2])
        let half = try XCTUnwrap(raster.nsImage(v) as? LoomIconImage)
        _ = drawn(half, density: 1.5)
        XCTAssertEqual(half.rasteredScales, [2])
        let plain = try XCTUnwrap(raster.nsImage(v) as? LoomIconImage)
        _ = drawn(plain, density: 1)
        XCTAssertEqual(plain.rasteredScales, [1])
    }

    func testImagesAskedWithoutHintsChooseLikeAnImageHoldingBothRasters() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let v = try vector()
        for scaling in [LoomVectorTable.Scaling.vector, .raster] {
            let image = try XCTUnwrap(raster.nsImage(v, scaling: scaling) as? LoomIconImage)
            let eager = NSImage(size: v.size)
            if scaling == .vector { eager.addRepresentation(LoomIconImageRep(LoomIconDrawing(v))) }
            for scale in [1, 2] {
                let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(raster.image(v, scale: CGFloat(scale))))
                rep.size = v.size
                eager.addRepresentation(rep)
            }
            var a = CGRect(origin: .zero, size: v.size), b = a
            let chosen = try XCTUnwrap(image.cgImage(forProposedRect: &a, context: nil, hints: nil))
            let expected = try XCTUnwrap(eager.cgImage(forProposedRect: &b, context: nil, hints: nil))
            XCTAssertEqual(image.rasteredScales, [1, 2])
            XCTAssertEqual(chosen.width, expected.width)
            XCTAssertEqual(a, b)
        }
    }

    func testRasterScaledImagesResampleTheirLargestRaster() throws {
        let raster = LoomIconRaster(byteLimit: 1 << 20, countLimit: 16)
        let image = try XCTUnwrap(raster.nsImage(try vector(), scaling: .raster) as? LoomIconImage)
        XCTAssertEqual(image.representations.count, 0)
        _ = drawn(image, density: 3)
        XCTAssertEqual(image.rasteredScales, [2])
        XCTAssertFalse(image.representations.contains { $0 is LoomIconImageRep })
    }
}
