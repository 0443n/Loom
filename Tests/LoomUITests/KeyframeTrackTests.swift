import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class KeyframeTrackTests: XCTestCase {
    func testSpringFunctionsMatchTheAnalyticCurvesTheyReplace() throws {
        typealias Oracle = CallWindowTransitionOracle
        let springs: [Oracle.Spring] = [.position, .width, .height, .openness, .collapse, .reveal, .bounce]
        for spring in springs {
            let ours = LoomSpringCurve(omega: spring.omega, damping: spring.damping)
            for i in 0...240 {
                let t = Double(i) / 120
                XCTAssertEqual(ours.remaining(at: t), Double(spring.remaining(at: t)), accuracy: 1e-12)
                if spring.damping < 1 { XCTAssertEqual(ours.impulse(at: t), Double(spring.impulse(at: t)), accuracy: 1e-12) }
            }
            for (distance, tolerance) in [(0.0, 0.2), (1.0, 0.002), (520.0, 0.2), (37.5, 0.2)] {
                let channel = Oracle.Channel(from: 0, to: CGFloat(distance), spring: spring, tolerance: CGFloat(tolerance))
                XCTAssertEqual(ours.settlingTime(distance: distance, tolerance: tolerance), channel.settlingTime, accuracy: 1e-12)
            }
        }
        let view = LoomView(document: try LoomCompiler.compile("""
        import motion
        Rect().frame(width: 10, height: 10).keyframes(x: motion.springSamples(10, 20, 21, 0.84, 5, 0.4),
            y: [motion.springSettle(600, 0.2, 22.5, 0.74), motion.springImpulse(0.05, 20, 0.45), motion.springRemaining(0.1, 23.56, 1)], duration: 1).id("a")
        """), frame: CGRect(x: 0, y: 0, width: 50, height: 20))
        view.updateNow()
        let curve = LoomSpringCurve(omega: 21, damping: 0.84)
        let tracks = try XCTUnwrap(view.element(id: "a")?.style.keyframes?.values)
        let samples = try XCTUnwrap(tracks["x"])
        let y = try XCTUnwrap(tracks["y"])
        XCTAssertEqual(samples.count, 5)
        XCTAssertEqual(samples[4], 20)
        XCTAssertEqual(samples[2], 20 - 10 * curve.remaining(at: 0.2), accuracy: 1e-12)
        XCTAssertEqual(y[0], Oracle.Channel(from: 0, to: 600, spring: .width, tolerance: 0.2).settlingTime, accuracy: 1e-12)
        XCTAssertEqual(y[1], Double(Oracle.Spring.bounce.impulse(at: 0.05)), accuracy: 1e-12)
        XCTAssertEqual(y[2], Double(Oracle.Spring.collapse.remaining(at: 0.1)), accuracy: 1e-12)
    }

    func testCornerRadiusMaskAndLongTracksRunOnTheViewsOwnLayers() throws {
        let view = LoomView(document: try LoomCompiler.compile("""
        state on = true
        ZStack(alignment: .topLeading) {
            Rect().fill("#ff0000").frame(width: 100, height: 60).cornerRadius(8).shadow(color: "#000000", radius: 10, y: 4, opacity: 0.5).anchor(.center)
                .keyframes(width: map(range(300), i => 40 + i / 5), cornerRadius: map(range(300), i => i / 30), duration: 2.5).id("a")
            Rect().fill("#00ff00").frame(width: 100, height: 60).margin(top: 80)
                .keyframes(maskWidth: on ? [20, 100] : [], maskHeight: on ? [10, 60] : [], maskRadius: on ? [5, 0] : [], maskY: on ? [-10, 0] : [], opacity: [1, 1], duration: 0.3).id("b")
        }
        """), frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        view.updateNow()
        let a = try XCTUnwrap(view.element(id: "a")?.renderObject as? CALayer)
        let radius = try XCTUnwrap(a.animation(forKey: "loom.kf.cornerRadius") as? CAKeyframeAnimation)
        XCTAssertEqual(radius.values?.count, 300)
        XCTAssertEqual((radius.values?.last as? NSNumber)?.doubleValue ?? 0, 299.0 / 30, accuracy: 1e-9)
        let shadow = try XCTUnwrap(a.animation(forKey: "loom.kf.shadowPath") as? CAKeyframeAnimation)
        XCTAssertEqual(shadow.values?.count, 300)
        let firstPath = (shadow.values?.first as! CGPath).boundingBox
        XCTAssertEqual(firstPath.width, 40, accuracy: 1e-9)
        XCTAssertEqual(firstPath.height, 60, accuracy: 1e-9)
        let b = try XCTUnwrap(view.element(id: "b")?.renderObject as? CALayer)
        let mask = try XCTUnwrap(b.mask)
        XCTAssertEqual(mask.name, Renderer.keyframeMaskName)
        XCTAssertEqual(mask.bounds.size, CGSize(width: 100, height: 60))
        XCTAssertEqual(mask.position, CGPoint(x: b.bounds.midX, y: b.bounds.midY))
        let widths = try XCTUnwrap(mask.animation(forKey: "loom.kf.maskWidth") as? CAKeyframeAnimation)
        XCTAssertEqual(widths.keyPath, "bounds.size.width")
        let offsets = try XCTUnwrap(mask.animation(forKey: "loom.kf.maskY") as? CAKeyframeAnimation)
        XCTAssertTrue(offsets.isAdditive)
        XCTAssertEqual((offsets.values?.first as? NSNumber)?.doubleValue, -10)
        XCTAssertNotNil(mask.animation(forKey: "loom.kf.maskRadius"))
        XCTAssertNil(b.animation(forKey: "loom.kf.maskWidth"))
        view.runtime.set("on", .bool(false))
        view.updateNow()
        XCTAssertNil(b.mask)
    }
}
