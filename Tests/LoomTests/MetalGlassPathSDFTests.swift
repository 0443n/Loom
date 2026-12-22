import Foundation
import LoomCore
import XCTest

final class MetalGlassPathSDFTests: XCTestCase {
    func testMarginFollowsTheCapturedSwiftUIShapeImages() {
        XCTAssertEqual(MetalGlassPathSDF.margin(m: 190), 37.90279930729474, accuracy: 1e-12)
        XCTAssertEqual(MetalGlassPathSDF.margin(m: 160), 37.90279930729474, accuracy: 1e-12)
        XCTAssertEqual(MetalGlassPathSDF.margin(m: 150), 33.9567669781506, accuracy: 1e-12)
        XCTAssertEqual(MetalGlassPathSDF.margin(m: 100), 15.20403615531149, accuracy: 1e-12)
        XCTAssertEqual(MetalGlassPathSDF.margin(m: 80), 8.890357668551713, accuracy: 1e-12)
        XCTAssertEqual(MetalGlassPathSDF.margin(m: 40), 8.890357668551713, accuracy: 1e-12)
        let mid = MetalGlassPathSDF.margin(m: 115)
        XCTAssertGreaterThan(mid, 15.20403615531149)
        XCTAssertLessThan(mid, 26.2473000454228)
    }

    func testImageRectIsTheGrownBoxRoundedOutToWholePoints() {
        XCTAssertEqual(MetalGlassPathSDF.imageRect(box: [0.11088876850449481, 0, 199.77822246299098, 190]), [-38, -38, 276, 266])
        XCTAssertEqual(MetalGlassPathSDF.imageRect(box: [5.8708399882238345, 0, 188.25832002355233, 170]), [-33, -38, 266, 246])
        XCTAssertEqual(MetalGlassPathSDF.imageRect(box: [0, 0, 200, 180]), [-38, -38, 276, 256])
        XCTAssertEqual(MetalGlassPathSDF.imageRect(box: [0, 0, 200, 150]), [-34, -34, 268, 218])
    }

    func testJumpFloodStepsHalveDownToOne() {
        XCTAssertEqual(MetalGlassPathSDF.jumps(width: 552, height: 532), [512, 256, 128, 64, 32, 16, 8, 4, 2, 1])
        XCTAssertEqual(MetalGlassPathSDF.jumps(width: 3, height: 2), [2, 1])
    }

    func testHalfBitsAreBinary16() {
        XCTAssertEqual(MetalGlassPathSDF.halfBits(0.5), 0x3800)
        XCTAssertEqual(MetalGlassPathSDF.halfBits(1), 0x3c00)
        XCTAssertEqual(MetalGlassPathSDF.halfBits(512), 0x6000)
        XCTAssertEqual(MetalGlassPathSDF.halfBits(-2), 0xc000)
        XCTAssertEqual(MetalGlassPathSDF.halfBits(0), 0)
        XCTAssertEqual(MetalGlassPathSDF.halfBits(1e-7), 2)
        XCTAssertEqual(MetalGlassPathSDF.halves([0.5, 1]), [0x00, 0x38, 0x00, 0x3c])
    }

    func testContentOffscreenIsTheGlassAtA23PixelInsetRoundedUpTo64() {
        XCTAssertEqual(MetalGlassForeground.contentOffscreen(glassPixels: [200, 150, 400, 300]), [177, 127, 448, 384])
        XCTAssertEqual(MetalGlassForeground.contentOffscreen(glassPixels: [0, 0, 240, 200]), [-23, -23, 320, 256])
        XCTAssertEqual(MetalGlassForeground.contentOffscreen(glassPixels: [0, 0, 600, 120]), [-23, -23, 704, 192])
        let f = MetalGlassForeground.contentLensing
        XCTAssertEqual(f.refractionAmount, -16)
        XCTAssertEqual(f.aberrationAmount, -5)
        XCTAssertEqual(f.aberrationAngle, Double.pi / 2)
    }
}
