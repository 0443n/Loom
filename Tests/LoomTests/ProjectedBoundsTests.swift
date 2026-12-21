import Foundation
import LoomGeometry
import XCTest

final class ProjectedBoundsTests: XCTestCase {
    private let tolerance: CGFloat = 1e-9
    private let rect = CGRect(x: 10, y: 20, width: 30, height: 40)

    func testRotation() {
        assertRect(LoomTransform3D.identity.projectedBounds(of: rect), rect)

        let quarterTurn = LoomTransform3D.identity.rotatedBy(angle: .pi / 2, x: 0, y: 0, z: 1)
        assertRect(quarterTurn.projectedBounds(of: rect), CGRect(x: -60, y: 10, width: 40, height: 30))
    }

    func testReflection() {
        let mirrorX = LoomTransform3D.identity.scaledBy(x: -1, y: 1, z: 1)
        assertRect(mirrorX.projectedBounds(of: rect), CGRect(x: -40, y: 20, width: 30, height: 40))

        let mirrorY = LoomTransform3D.identity.scaledBy(x: 1, y: -1, z: 1)
        assertRect(mirrorY.projectedBounds(of: rect), CGRect(x: 10, y: -60, width: 30, height: 40))
    }

    func testPerspective() {
        var tilted = LoomTransform3D.identity
        tilted.m14 = 0.01
        let square = CGRect(x: 0, y: 0, width: 100, height: 100)
        assertRect(tilted.projectedBounds(of: square), CGRect(x: 0, y: 0, width: 50, height: 100))

        var camera = LoomTransform3D.identity
        camera.m34 = -1.0 / 500
        let centered = CGRect(x: -100, y: -50, width: 200, height: 100)
        assertRect(camera.projectedBounds(of: centered), centered)
        assertRect(camera.projectedBounds(of: centered, depth: -500), CGRect(x: -50, y: -25, width: 100, height: 50))
    }

    func testEyePlane() {
        var tilted = LoomTransform3D.identity
        tilted.m14 = -0.01

        XCTAssertNil(tilted.projectedBounds(of: CGRect(x: 0, y: 0, width: 200, height: 100)))
        XCTAssertNil(tilted.projectedBounds(of: CGRect(x: 0, y: 0, width: 100, height: 100)))
        assertRect(
            tilted.projectedBounds(of: CGRect(x: 0, y: 0, width: 50, height: 100)),
            CGRect(x: 0, y: 0, width: 100, height: 200)
        )

        var behind = LoomTransform3D.identity
        behind.m44 = -1
        XCTAssertNil(behind.projectedBounds(of: rect))

        var camera = LoomTransform3D.identity
        camera.m34 = -1.0 / 500
        XCTAssertNil(camera.projectedBounds(of: rect, depth: 500))
    }

    func testNonfiniteInput() {
        XCTAssertNil(LoomTransform3D.identity.projectedBounds(of: CGRect(x: CGFloat.infinity, y: 0, width: 1, height: 1)))
        XCTAssertNil(LoomTransform3D.identity.projectedBounds(of: rect, depth: .nan))

        var broken = LoomTransform3D.identity
        broken.m11 = .nan
        XCTAssertNil(broken.projectedBounds(of: rect))
    }

    private func assertRect(_ actual: CGRect?, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else {
            XCTFail("expected \(expected), got nil", file: file, line: line)
            return
        }
        XCTAssertEqual(actual.origin.x, expected.origin.x, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(actual.origin.y, expected.origin.y, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(actual.size.width, expected.size.width, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(actual.size.height, expected.size.height, accuracy: tolerance, file: file, line: line)
    }
}
