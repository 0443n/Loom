import AppKit
import LoomCore
import LoomUI
import XCTest

final class ImplicitMotionTests: XCTestCase {
    func testChangesShareACurveAndUnchangedPropertiesStayStill() throws {
        let layer = CALayer()
        let curve = LoomCurve(kind: .timing("easeOut"), duration: 0.2, delay: 0)
        layer.actions = ["opacity": NSNull(), "position": NSNull()]
        LoomCurve.update(layer, properties: [.position, .opacity, .cornerRadius], curve: curve) {
            layer.position = CGPoint(x: 30, y: 5)
            layer.opacity = 0.5
        }
        XCTAssertEqual(layer.opacity, 0.5)
        XCTAssertEqual(layer.position.x, 30)
        let fade = try XCTUnwrap(layer.animation(forKey: "opacity") as? CABasicAnimation)
        XCTAssertEqual(fade.fromValue as? Float, 1)
        XCTAssertEqual(fade.toValue as? Float, 0.5)
        XCTAssertEqual(layer.animation(forKey: "position")?.duration, 0.2)
        XCTAssertNil(layer.animation(forKey: "cornerRadius"))
        LoomCurve.update(layer, properties: [.opacity], curve: nil) { layer.opacity = 1 }
        XCTAssertNil(layer.animation(forKey: "opacity"))
        XCTAssertNotNil(layer.animation(forKey: "position"))
    }

    func testColorAndFrameCanBeRetargetedWithoutReplayingTheColor() throws {
        let layer = CALayer()
        let first = CGColor(gray: 0, alpha: 1)
        let last = CGColor(gray: 1, alpha: 1)
        layer.backgroundColor = first
        LoomCurve.update(layer, properties: [.backgroundColor], curve: LoomCurve(kind: .timing("linear"), duration: 0.4, delay: 0)) {
            layer.backgroundColor = last
        }
        let color = try XCTUnwrap(layer.animation(forKey: "backgroundColor") as? CABasicAnimation)
        XCTAssertTrue(CFEqual(first, color.fromValue as CFTypeRef))
        XCTAssertTrue(CFEqual(last, color.toValue as CFTypeRef))
        LoomCurve.update(layer, properties: [.backgroundColor, .bounds], curve: .spring(response: 0.3, bounce: 0)) {
            layer.bounds.size = CGSize(width: 10, height: 20)
            layer.backgroundColor = last
        }
        XCTAssertTrue(layer.animation(forKey: "bounds") is CASpringAnimation)
        XCTAssertEqual(layer.animation(forKey: "backgroundColor")?.duration, color.duration)
    }

    func testDelayedSpringAndImmediateInterruption() throws {
        let layer = CALayer()
        let curve = LoomCurve.spring(response: 0.3, bounce: 0, delay: 0.1)
        LoomCurve.update(layer, properties: [.transform], curve: curve) {
            layer.transform = CATransform3DMakeScale(2, 2, 1)
        }
        let group = try XCTUnwrap(layer.animation(forKey: "transform") as? CAAnimationGroup)
        let spring = try XCTUnwrap(group.animations?.first as? CASpringAnimation)
        XCTAssertEqual(spring.beginTime, 0.1)
        XCTAssertEqual(spring.fillMode, .backwards)
        LoomCurve.update(layer, properties: [.transform], curve: nil) { layer.transform = CATransform3DIdentity }
        XCTAssertNil(layer.animation(forKey: "transform"))
    }
}
