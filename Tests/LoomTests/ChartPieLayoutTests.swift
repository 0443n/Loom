import XCTest
@testable import LoomCore

final class ChartPieLayoutTests: XCTestCase {
    private let layout = ChartPieLayout(size: CGSize(width: 400, height: 300))

    private func slice(_ fraction: Double, from start: Double = 0) -> ChartPieSlice {
        ChartPieSlice(seriesIndex: 0, sum: 1, fraction: fraction, startAngle: start, endAngle: start + fraction * 2 * .pi, percentText: "")
    }

    func testPieFillsTheShorterSideAndLeavesRoomForTheRaisedSlice() {
        XCTAssertEqual(layout.center, CGPoint(x: 200, y: 150))
        XCTAssertEqual(layout.radius, 150)
        XCTAssertEqual(layout.sliceRadius, 140)
    }

    func testRaisedSliceMovesAlongItsMiddle() {
        let half = slice(0.5)
        XCTAssertEqual(layout.sector(half, sliceCount: 2, pop: 0).center, layout.center)
        let raised = layout.sector(half, sliceCount: 2, pop: 1).center
        XCTAssertEqual(Double(raised.x), 200, accuracy: 1e-9)
        XCTAssertEqual(Double(raised.y), 160, accuracy: 1e-9)
        XCTAssertEqual(Double(layout.sector(half, sliceCount: 2, pop: 0.5).center.y), 155, accuracy: 1e-9)
        XCTAssertEqual(layout.sector(slice(1), sliceCount: 1, pop: 1).center, layout.center)
    }

    func testLabelsShrinkAndMoveOutwardsWithTheSlice() throws {
        let large = try XCTUnwrap(layout.sector(slice(0.5), sliceCount: 2, pop: 0).label)
        XCTAssertEqual(large.fontSize, 22)
        XCTAssertEqual(Double(large.center.x), 200, accuracy: 1e-9)
        XCTAssertEqual(Double(large.center.y), 220, accuracy: 1e-9)

        let small = try XCTUnwrap(layout.sector(slice(0.0625, from: -.pi / 16), sliceCount: 2, pop: 0).label)
        XCTAssertEqual(small.fontSize, 13)
        XCTAssertEqual(Double(small.center.x), 305, accuracy: 1e-9)
        XCTAssertEqual(Double(small.center.y), 150, accuracy: 1e-9)
    }

    func testRaisedLabelMovesWithItsSlice() throws {
        let rest = try XCTUnwrap(layout.sector(slice(0.5), sliceCount: 2, pop: 0).label)
        let raised = try XCTUnwrap(layout.sector(slice(0.5), sliceCount: 2, pop: 1).label)
        XCTAssertEqual(Double(raised.center.y - rest.center.y), 10, accuracy: 1e-9)
    }

    func testThinSlicesHaveNoLabel() {
        XCTAssertNil(layout.sector(slice(0.0149), sliceCount: 3, pop: 0).label)
        XCTAssertNotNil(layout.sector(slice(0.015), sliceCount: 3, pop: 0).label)
    }

    func testEmptyAreaKeepsAUsableFontSize() throws {
        let label = try XCTUnwrap(ChartPieLayout(size: .zero).sector(slice(1), sliceCount: 1, pop: 0).label)
        XCTAssertEqual(label.fontSize, 1)
    }
}
