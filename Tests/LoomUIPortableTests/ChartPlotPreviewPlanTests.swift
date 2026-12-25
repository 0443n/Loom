import XCTest
import LoomCore
import LoomGeometry
@testable import LoomUI

final class ChartPlotPreviewPlanTests: XCTestCase {
    func testOutlineStyleAndPreviewContextPlan() throws {
        let sharp = ChartPlotOutlineStyle(step: true)
        XCTAssertTrue(sharp.sharpCorners)
        XCTAssertEqual(sharp.lineWidth, ChartSeriesPaint.lineWidth)
        XCTAssertEqual(sharp.miterLimit, 10)

        let smooth = ChartPlotOutlineStyle(step: false)
        XCTAssertFalse(smooth.sharpCorners)

        for side: CGFloat in [0, -1, 8_193, .infinity, .nan] {
            XCTAssertNil(ChartPlotPreviewContextPlan(size: CGSize(width: side, height: 40), scale: 2, type: .line))
            XCTAssertNil(ChartPlotPreviewContextPlan(size: CGSize(width: 40, height: side), scale: 2, type: .line))
        }
        XCTAssertEqual(ChartPlotPreviewContextPlan(size: CGSize(width: 20.2, height: 8_192), scale: 2, type: .line)?.width, 41)
        let plan = try XCTUnwrap(ChartPlotPreviewContextPlan(size: CGSize(width: 120, height: 40), scale: 2, type: .step))
        XCTAssertEqual(plan.width, 240)
        XCTAssertEqual(plan.height, 80)
        XCTAssertEqual(plan.translateY, 80)
        XCTAssertEqual(plan.scaleX, 2)
        XCTAssertEqual(plan.scaleY, -2)
        XCTAssertEqual(plan.lineWidth, ChartSeriesPaint.previewLineWidth(.step))
        XCTAssertTrue(plan.sharpJoin)

        let linePlan = try XCTUnwrap(ChartPlotPreviewContextPlan(size: CGSize(width: 120, height: 40), scale: 2, type: .line))
        XCTAssertFalse(linePlan.sharpJoin)
    }
}
