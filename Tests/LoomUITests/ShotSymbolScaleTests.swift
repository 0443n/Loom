import AppKit
import LoomUI
@testable import LoomTools
import XCTest

final class ShotSymbolScaleTests: XCTestCase {
    func testShotSymbolsRasterizeAtTheShotScaleInSRGB() throws {
        let image = NSImage(size: NSSize(width: 12, height: 10), flipped: false) { rect in
            NSColor.black.setFill()
            rect.fill()
            return true
        }
        let raster = try XCTUnwrap(LoomTheme.rasterize(image, scale: 2))
        XCTAssertEqual(raster.width, 24)
        XCTAssertEqual(raster.height, 20)
        XCTAssertEqual(raster.colorSpace?.name, CGColorSpace.sRGB)
    }

    func testShotSymbolRasterRefusesEmptyAndOversizedImages() {
        XCTAssertNil(LoomTheme.rasterize(NSImage(size: .zero), scale: 2))
        XCTAssertNil(LoomTheme.rasterize(NSImage(size: NSSize(width: 4096, height: 8)), scale: 2))
    }
}
