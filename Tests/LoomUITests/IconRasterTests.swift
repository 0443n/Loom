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
