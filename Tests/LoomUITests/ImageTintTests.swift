import Cocoa
import XCTest
import LoomUI

final class ImageTintTests: XCTestCase {
    func testTintCacheRespectsScaleAndFlipping() throws {
        let context = try XCTUnwrap(LoomRasterSpace.context(width: 4, height: 2))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 1))
        let icon = NSImage(cgImage: try XCTUnwrap(context.makeImage()), size: NSSize(width: 4, height: 2))
        let color = NSColor(srgbRed: 0.3, green: 0.2, blue: 0.6, alpha: 0.5)
        let direct = icon.precomposed(color, scale: 1), flipped = icon.precomposed(color, flipVertical: true, scale: 1)
        let pixels = try XCTUnwrap(direct.dataProvider?.data as Data?)
        XCTAssertEqual(flipped.dataProvider?.data as Data?, pixels.suffix(direct.bytesPerRow) + pixels.prefix(direct.bytesPerRow))
        XCTAssertEqual(icon.precomposed(color, scale: 2).width, 8)
        XCTAssertTrue(direct === icon.precomposed(color, scale: 1))
    }
}
