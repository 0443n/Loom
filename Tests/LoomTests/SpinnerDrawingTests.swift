import LoomGeometry
import XCTest

final class SpinnerDrawingTests: XCTestCase {
    func testFinGeometryUsesTheShorterSideAndTheActualCenter() {
        let sizes = [LoomSize(width: 64, height: 96), LoomSize(width: 96, height: 64)]
        let centers = [LoomPoint(x: 32, y: 48), LoomPoint(x: 48, y: 32)]

        for (size, center) in zip(sizes, centers) {
            let geometry = SpinnerDrawing.geometry(for: size)
            XCTAssertEqual(geometry.center, center)
            XCTAssertEqual(geometry.finStart, LoomPoint(y: 15))
            XCTAssertEqual(geometry.finEnd, LoomPoint(y: 27))
            XCTAssertEqual(geometry.lineWidth, 5.5)
        }
    }

    func testZeroLengthFinStaysAtTheCenter() {
        let geometry = SpinnerDrawing.geometry(for: LoomSize(width: 0, height: 64))
        XCTAssertEqual(geometry.center, LoomPoint(y: 32))
        XCTAssertEqual(geometry.finStart, .zero)
        XCTAssertEqual(geometry.finEnd, .zero)
        XCTAssertEqual(geometry.lineWidth, 0)
    }

    func testFinTimingAngleAndOpacityWrap() {
        XCTAssertEqual(SpinnerDrawing.finCount, 12)
        XCTAssertEqual(SpinnerDrawing.stepInterval, 0.04)
        XCTAssertEqual(SpinnerDrawing.stepAngle, .pi / 6)
        XCTAssertEqual(SpinnerDrawing.stoppedAlpha, 0.15)
        XCTAssertEqual(SpinnerDrawing.alpha(at: 0, phase: 0), 1)
        XCTAssertEqual(SpinnerDrawing.alpha(at: 1, phase: 0), 0.85, accuracy: 0.00001)
        XCTAssertEqual(SpinnerDrawing.alpha(at: 11, phase: 1), 1)
        XCTAssertEqual(SpinnerDrawing.alpha(at: 11, phase: 3), 0.7225, accuracy: 0.00001)
    }
}
