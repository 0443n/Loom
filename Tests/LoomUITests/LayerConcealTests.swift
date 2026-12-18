import QuartzCore
import XCTest
@testable import LoomUI

final class LayerConcealTests: XCTestCase {
    func testSafetyConcealRemovesItselfAndShowClearsIt() {
        let layers = [CALayer(), CALayer()]
        LoomLayerConceal.hide(layers, key: "conceal", safety: 4)
        for layer in layers {
            let animation = layer.animation(forKey: "conceal") as? CABasicAnimation
            XCTAssertEqual(animation?.keyPath, "opacity")
            XCTAssertEqual(animation?.fromValue as? Int, 0)
            XCTAssertEqual(animation?.toValue as? Int, 0)
            XCTAssertEqual(animation?.duration, 4)
            XCTAssertEqual(animation?.isRemovedOnCompletion, true)
            XCTAssertEqual(animation?.fillMode, .removed)
            XCTAssertEqual(layer.opacity, 1)
        }
        LoomLayerConceal.show(layers, key: "conceal")
        XCTAssertTrue(layers.allSatisfy { $0.animation(forKey: "conceal") == nil })
    }

    func testConcealWithoutSafetyHoldsUntilShown() {
        let layer = CALayer()
        LoomLayerConceal.hide([layer], key: LoomFlights.concealKey)
        let animation = layer.animation(forKey: LoomFlights.concealKey) as? CABasicAnimation
        XCTAssertEqual(animation?.isRemovedOnCompletion, false)
        XCTAssertEqual(animation?.fillMode, .both)
        LoomLayerConceal.show([layer], key: LoomFlights.concealKey)
        XCTAssertNil(layer.animation(forKey: LoomFlights.concealKey))
    }
}
