import Foundation
import LoomGeometry
import XCTest

final class AnchorTransformTests: XCTestCase {
    private let tolerance: CGFloat = 1e-9

    func testCorner() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 50)
        let transform = LoomTransform3D.identity
            .scaledBy(x: 2, y: 3, z: 1)
            .anchored(at: CGPoint(x: 1, y: 1), in: bounds)

        assertPoint(apply(transform, CGPoint(x: 100, y: 50)), CGPoint(x: 100, y: 50))
        assertPoint(apply(transform, CGPoint(x: 0, y: 0)), CGPoint(x: -100, y: -100))
        assertPoint(apply(transform, CGPoint(x: 50, y: 50)), CGPoint(x: 0, y: 50))
    }

    func testOffsetCenter() {
        let bounds = CGRect(x: 10, y: 20, width: 100, height: 50)
        let center = CGPoint(x: 60, y: 45)
        XCTAssertEqual(LoomTransform3D.anchorPoint(CGPoint(x: 0.5, y: 0.5), in: bounds), center)

        let rotation = LoomTransform3D.identity
            .rotatedBy(angle: .pi / 2, x: 0, y: 0, z: 1)
            .anchored(at: CGPoint(x: 0.5, y: 0.5), in: bounds)
        assertPoint(apply(rotation, center), center)
        assertPoint(apply(rotation, CGPoint(x: 110, y: 45)), CGPoint(x: 60, y: 95))
        assertPoint(apply(rotation, CGPoint(x: 60, y: 20)), CGPoint(x: 85, y: 45))

        let scale = LoomTransform3D.identity
            .scaledBy(x: 0.5, y: 2, z: 1)
            .anchored(at: CGPoint(x: 0.5, y: 0.5), in: bounds)
        assertPoint(apply(scale, center), center)
        assertPoint(apply(scale, CGPoint(x: 10, y: 20)), CGPoint(x: 35, y: -5))
    }

    func testExternalAnchor() {
        let bounds = CGRect(x: -20, y: 40, width: 80, height: 40)
        let anchor = CGPoint(x: 1.5, y: -0.25)
        let pivot = CGPoint(x: 100, y: 30)
        XCTAssertEqual(LoomTransform3D.anchorPoint(anchor, in: bounds), pivot)

        let local = LoomTransform3D.identity
            .rotatedBy(angle: .pi / 2, x: 0, y: 0, z: 1)
            .scaledBy(x: 2, y: 2, z: 1)
            .anchored(at: anchor, in: bounds)
        assertPoint(apply(local, pivot), pivot)
        assertPoint(apply(local, CGPoint(x: 110, y: 30)), CGPoint(x: 100, y: 50))

        let parent = LoomTransform3D.identity.translatedBy(x: 7, y: -3, z: 0)
        let composed = local.concatenating(parent)
        assertPoint(apply(composed, pivot), CGPoint(x: 107, y: 27))
        assertPoint(apply(composed, CGPoint(x: 110, y: 30)), CGPoint(x: 107, y: 47))
    }

    private func apply(_ t: LoomTransform3D, _ p: CGPoint) -> CGPoint {
        let x = p.x * t.m11 + p.y * t.m21 + t.m41
        let y = p.x * t.m12 + p.y * t.m22 + t.m42
        let w = p.x * t.m14 + p.y * t.m24 + t.m44
        return CGPoint(x: x / w, y: y / w)
    }

    private func assertPoint(_ actual: CGPoint, _ expected: CGPoint, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: tolerance, file: file, line: line)
    }
}
