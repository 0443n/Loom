import XCTest
@testable import LoomUI

final class ImageLoadTests: XCTestCase {
    @MainActor func testReentrantLoadCancelsObsoleteRequestAndIgnoresLateDelivery() throws {
        let load = LoomImageLoad()
        let image = try XCTUnwrap(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)?.makeImage())
        var cancellations = 0
        load.load { old in
            load.load { current in
                current(image, false)
                return LoomImageRequest { cancellations += 1 }
            }
            old(nil, false)
            return LoomImageRequest { cancellations += 1 }
        }
        XCTAssertTrue(load.image === image)
        XCTAssertEqual(cancellations, 1)
        load.clear()
        XCTAssertNil(load.image)
        XCTAssertEqual(cancellations, 2)
    }

    @MainActor func testProtectedRequestCannotReappearAfterReuse() {
        guard #available(macOS 10.15, *) else { return }
        let load = LoomImageLoad()
        load.preventsCapture = true
        XCTAssertNotNil(load.layer.mask)
        load.preventsCapture = false
        LoomCaptureMask.drainForTesting()
        XCTAssertNil(load.layer.mask)
    }
}
