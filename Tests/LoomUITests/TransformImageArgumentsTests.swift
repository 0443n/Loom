import Cocoa
import XCTest
import LoomUI

final class TransformImageArgumentsTests: XCTestCase {
    func value(corners: LoomImageOptions = .init(), mode: TransformImageResizeMode = .none, size: NSSize = NSSize(width: 30, height: 40), bounds: NSSize = NSSize(width: 50, height: 60), color: TransformImageEmptyColor? = nil, scale: CGFloat = 2, mirror: Bool = false, object: Int = 0) -> TransformImageArguments {
        TransformImageArguments(corners: corners, imageSize: size, boundingSize: bounds, resizeMode: mode, emptyColor: color, scale: scale, someObject: object, mirror: mirror)
    }

    func testEveryDrawingFieldParticipatesInEquality() {
        let base = value()
        let variants = [
            value(mode: .blurBackground), value(mode: .fill(.red)),
            value(mode: .fillTransparent), value(mode: .imageColor(.blue)),
            value(size: NSSize(width: 31, height: 40)), value(bounds: NSSize(width: 50, height: 61)),
            value(color: .color(.red)), value(scale: 3), value(mirror: true), value(object: 1),
            value(corners: .init(radius: 1)),
            value(corners: .init(topLeft: 2, topRight: 0, bottomLeft: 0, bottomRight: 0))
        ]
        XCTAssertEqual(Set([base] + variants).count, variants.count + 1)
        XCTAssertEqual(base, value())
        for (index, other) in variants.enumerated() { XCTAssertNotEqual(base, other, "field=\(index)") }
    }

    func testCornerPathKeepsTheSpecifiedPairOfCornersSquare() {
        let path = LoomImageOptions(topLeft: 12, bottomRight: 12).cornerPath(in: CGRect(x: 3, y: 5, width: 30, height: 30))
        XCTAssertFalse(path.contains(CGPoint(x: 4, y: 6)))
        XCTAssertTrue(path.contains(CGPoint(x: 32, y: 6)))
        XCTAssertTrue(path.contains(CGPoint(x: 4, y: 34)))
        XCTAssertFalse(path.contains(CGPoint(x: 32, y: 34)))
    }

    func testCornerRadiiProduceDistinctCacheKeys() {
        let values = [0, CGFloat.ulpOfOne, 1, 2, 8].map { value(corners: .init(bottomLeft: $0)) }
        XCTAssertEqual(Set(values).count, values.count)
        XCTAssertEqual(value(corners: .init(bottomLeft: -0)), value())
    }
}
