import XCTest
import AppKit
import LoomUI

final class GraphicsBytesTests: XCTestCase {
    func testSvgPathKeepsItsGeometry() throws {
        let path = try XCTUnwrap(LoomEffects.vectorPath("M1,2 L3.5,-4 H7 V8 C1,2 3,4 5,6 Z "))
        let expected = CGMutablePath()
        expected.move(to: CGPoint(x: 1, y: 2))
        expected.addLine(to: CGPoint(x: 3.5, y: -4))
        expected.addLine(to: CGPoint(x: 7, y: -4))
        expected.addLine(to: CGPoint(x: 7, y: 8))
        expected.addCurve(to: CGPoint(x: 5, y: 6), control1: CGPoint(x: 1, y: 2), control2: CGPoint(x: 3, y: 4))
        expected.closeSubpath()
        XCTAssertEqual(path, expected)

        let shield = try XCTUnwrap(LoomEffects.vectorPath("M0.0,40 C0,20.3664202 20.1230605,0.0 32.5,0.0 C44.8769395,0.0 65,20.3664202 65,40 C65,47.217934 65,55.5505326 65,64.9977957 L32.5,79 L0.0,64.9977957 C0.0,55.0825772 0.0,46.7499786 0.0,40 Z"))
        XCTAssertEqual(shield.boundingBoxOfPath, CGRect(x: 0, y: 0, width: 65, height: 79))
        let badge = try XCTUnwrap(LoomEffects.vectorPath("M24.1237113,50.5927835 L40.8762887,50.5927835 L40.8762887,60.9793814 L32.5,64.0928525 L24.1237113,60.9793814 Z"))
        XCTAssertEqual(badge.boundingBoxOfPath.minX, 24.1237113, accuracy: 0.00001)
        XCTAssertEqual(badge.boundingBoxOfPath.minY, 50.5927835, accuracy: 0.00001)
        XCTAssertEqual(badge.boundingBoxOfPath.width, 16.7525774, accuracy: 0.00001)
        XCTAssertEqual(badge.boundingBoxOfPath.height, 13.500069, accuracy: 0.00001)
        XCTAssertNil(LoomEffects.vectorPath("M1,2 C1,2 3,4 5"))
    }

    func testPixelHelpersRejectShortOrInconsistentBuffers() {
        XCTAssertNil(LoomBitmap.image([], width: 1, height: 1, bytesPerRow: 64, space: deviceColorSpace))
        XCTAssertNil(LoomBitmap.image([UInt8](repeating: 0, count: 63), width: 1, height: 1, bytesPerRow: 64, space: deviceColorSpace))
        XCTAssertNil(LoomBitmap.image([UInt8](repeating: 0, count: 64), width: 0, height: 1, bytesPerRow: 64, space: deviceColorSpace))
        XCTAssertNil(LoomBitmap.image([UInt8](repeating: 0, count: 64), width: 17, height: 1, bytesPerRow: 64, space: deviceColorSpace))
        XCTAssertNil(LoomBitmap.image([UInt8](repeating: 0, count: 64), width: 1, height: Int.max / 2, bytesPerRow: 64, space: deviceColorSpace))
        let image = LoomBitmap.image([UInt8](repeating: 7, count: 200), width: 2, height: 3, bytesPerRow: 64, space: deviceColorSpace)
        XCTAssertEqual(image?.width, 2)
        XCTAssertEqual(image?.height, 3)
        XCTAssertEqual((image?.dataProvider?.data as Data?)?.count, 192)
    }

    func testGradientPreviewToleratesUnusualColorCounts() {
        XCTAssertEqual(LoomWallpaperGradient.preview(size: CGSize(width: 20, height: 20), colors: [.red, .green, .blue, .yellow, .white]).width, 20)
        XCTAssertEqual(LoomWallpaperGradient.preview(size: CGSize(width: 64, height: 64), colors: [.red]).width, 64)
        XCTAssertEqual(LoomWallpaperGradient.preview(size: CGSize(width: 4, height: 4), colors: []).width, 4)
    }

    func testImageCornersEquality() {
        let corners = LoomImageOptions(radius: 4)
        XCTAssertEqual(corners, LoomImageOptions(topLeft: 4, topRight: 4, bottomLeft: 4, bottomRight: 4))
        XCTAssertNotEqual(corners, LoomImageOptions(topLeft: 5, topRight: 4, bottomLeft: 4, bottomRight: 4))
        XCTAssertNotEqual(corners, LoomImageOptions(topLeft: 4, topRight: 5, bottomLeft: 4, bottomRight: 4))
        XCTAssertNotEqual(corners, LoomImageOptions(topLeft: 4, topRight: 4, bottomLeft: 5, bottomRight: 4))
    }
}
