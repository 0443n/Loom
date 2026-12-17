import AppKit
import XCTest
@testable import LoomUI

final class BitmapTests: XCTestCase {
    private static func pixels(_ image: CGImage) -> [UInt8] {
        let w = image.width, h = image.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: LoomRasterSpace.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setBlendMode(.copy)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return out
    }

    private static func paint(_ ctx: CGContext, _ w: Int, _ h: Int) {
        ctx.setFillColor(CGColor(colorSpace: LoomRasterSpace.sRGB, components: [0.2, 0.5, 0.9, 0.8])!)
        ctx.fillEllipse(in: CGRect(x: 1, y: 1, width: w - 2, height: h - 2))
        ctx.setStrokeColor(CGColor(colorSpace: LoomRasterSpace.sRGB, components: [0.9, 0.1, 0.1, 1])!)
        ctx.stroke(CGRect(x: 3.5, y: 2.5, width: Double(w) / 2, height: Double(h) / 3))
    }

    func testMatchesBitmapContextImage() {
        for (w, h) in [(1, 1), (7, 3), (48, 48), (130, 64), (600, 40), (803, 88)] {
            let reference = LoomRasterSpace.context(width: w, height: h, space: LoomRasterSpace.sRGB)!
            BitmapTests.paint(reference, w, h)
            let expected = reference.makeImage()!
            let bitmap = LoomBitmap(width: w, height: h, space: LoomRasterSpace.sRGB)!
            BitmapTests.paint(bitmap.context, w, h)
            let image = bitmap.makeImage()!
            XCTAssertEqual(image.width, w)
            XCTAssertEqual(image.height, h)
            XCTAssertEqual(image.bitmapInfo, expected.bitmapInfo)
            XCTAssertEqual(image.alphaInfo, expected.alphaInfo)
            XCTAssertEqual(image.bytesPerRow, expected.bytesPerRow)
            XCTAssertEqual(BitmapTests.pixels(image), BitmapTests.pixels(expected), "\(w)x\(h)")
        }
    }

    func testSharedStrideKeepsImageWidthAndClearsReusedColumns() throws {
        let space = LoomRasterSpace.sRGB
        let sizes = [(205, 22), (199, 22), (208, 22), (193, 22), (205, 22), (401, 50)]
        var snapshots: [(CGImage, CGImage)] = []
        for (width, height) in sizes {
            let reference = try XCTUnwrap(LoomRasterSpace.context(width: width, height: height, space: space))
            BitmapTests.paint(reference, width, height)
            let image = try XCTUnwrap(LoomBitmap.draw(width: width, height: height, space: space, shareStride: true) {
                BitmapTests.paint($0, width, height)
            })
            XCTAssertEqual(image.width, width)
            XCTAssertEqual(image.height, height)
            snapshots.append((image, try XCTUnwrap(reference.makeImage())))
        }
        for (image, expected) in snapshots {
            XCTAssertEqual(BitmapTests.pixels(image), BitmapTests.pixels(expected))
        }
    }

    func testRowsAreAlignedSoCoreAnimationUsesTheImageWithoutACopy() {
        for w in [1, 7, 13, 17, 48, 130, 601, 803] {
            let small = LoomBitmap(width: w, height: 3, space: LoomRasterSpace.sRGB)!
            XCTAssertEqual(small.makeImage()!.bytesPerRow % 64, 0, "\(w)x3")
            let large = LoomBitmap(width: w, height: 400, space: LoomRasterSpace.sRGB)!
            XCTAssertEqual(large.makeImage()!.bytesPerRow % 64, 0, "\(w)x400")
            let context = LoomRasterSpace.context(width: w, height: 3, space: LoomRasterSpace.sRGB)!
            XCTAssertEqual(context.makeImage()!.bytesPerRow % 64, 0, "context \(w)x3")
            XCTAssertLessThan(small.bytesPerRow - w * 4, 64)
        }
    }

    func testSixteenBitMatches() {
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
        let reference = CGContext(data: nil, width: 90, height: 50, bitsPerComponent: 16, bytesPerRow: 0, space: LoomRasterSpace.sRGB, bitmapInfo: info)!
        BitmapTests.paint(reference, 90, 50)
        let bitmap = LoomBitmap(width: 90, height: 50, space: LoomRasterSpace.sRGB, bitsPerComponent: 16, bitmapInfo: info)!
        BitmapTests.paint(bitmap.context, 90, 50)
        let image = bitmap.makeImage()!
        XCTAssertEqual(image.bitsPerComponent, 16)
        XCTAssertEqual(image.bitsPerPixel, 64)
        XCTAssertEqual(BitmapTests.pixels(image), BitmapTests.pixels(reference.makeImage()!))
    }

    func testBuffersAreFreedWithTheirImages() {
        let before = LoomBitmap.live
        autoreleasepool {
            var images: [CGImage] = []
            for side in [4, 20, 40, 80] {
                let bitmap = LoomBitmap(width: side, height: side, space: LoomRasterSpace.sRGB)!
                BitmapTests.paint(bitmap.context, side, side)
                images.append(bitmap.makeImage()!)
                XCTAssertNil(bitmap.makeImage())
            }
            _ = LoomBitmap(width: 30, height: 30, space: LoomRasterSpace.sRGB)
            let large = LoomBitmap(width: 300, height: 300, space: LoomRasterSpace.sRGB)!
            XCTAssertNotNil(large.makeImage())
            XCTAssertEqual(LoomBitmap.live, before + 4)
            let layer = CALayer()
            layer.contents = images[3]
            CATransaction.flush()
            layer.contents = nil
            images.removeAll()
        }
        CATransaction.flush()
        XCTAssertEqual(LoomBitmap.live, before)
    }

    func testImageOutlivesItsBitmap() {
        var image: CGImage?
        autoreleasepool {
            let bitmap = LoomBitmap(width: 60, height: 40, space: LoomRasterSpace.sRGB)!
            bitmap.context.setFillColor(CGColor(colorSpace: LoomRasterSpace.sRGB, components: [1, 0, 0, 1])!)
            bitmap.context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
            image = bitmap.makeImage()
        }
        let px = BitmapTests.pixels(image!)
        XCTAssertEqual(Array(px[0..<4]), [255, 0, 0, 255])
        XCTAssertEqual(Array(px[(px.count - 4)...]), [255, 0, 0, 255])
    }

    func testSmallSnapshotsStayIndependentAndStartClear() throws {
        let first = try XCTUnwrap(LoomBitmap.draw(width: 37, height: 23, space: LoomRasterSpace.sRGB) { ctx in
            ctx.translateBy(x: 1, y: 2)
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 36, height: 21))
        })
        let previous = Self.pixels(first)
        let next = try XCTUnwrap(LoomBitmap.draw(width: 37, height: 23, space: LoomRasterSpace.sRGB) { ctx in
            XCTAssertEqual(ctx.ctm, .identity)
        })
        XCTAssertTrue(Self.pixels(next).allSatisfy { $0 == 0 })
        XCTAssertTrue(previous.contains(255))
        XCTAssertEqual(Self.pixels(first), previous)
    }

    func testRejectsEmptyAndOverflowingSizes() {
        XCTAssertNil(LoomBitmap(width: 0, height: 10, space: LoomRasterSpace.sRGB))
        XCTAssertNil(LoomBitmap(width: 10, height: 0, space: LoomRasterSpace.sRGB))
        XCTAssertNil(LoomBitmap(width: Int.max / 2, height: Int.max / 2, space: LoomRasterSpace.sRGB))
    }
}
