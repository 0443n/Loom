import AppKit
import LoomCore
@testable import LoomUI
import XCTest

final class HostedMotionTests: XCTestCase {
    override func setUp() {
        super.setUp()
        LoomLayerPresentation.evaluatesAnimations = true
    }

    override func tearDown() {
        LoomLayerPresentation.evaluatesAnimations = false
        super.tearDown()
    }

    private func record(_ fields: [String: Value]) -> Value {
        .record(LoomRecord(fields))
    }

    func testGlideKeyframesInsertKinkCrossingsAndHoldWhereThePositionIsUndefined() {
        let clamp: (CGFloat) -> CGFloat? = { offset in min(100, max(0, offset)) }
        let path = LoomGlideFollow.keyframes(times: [0, 1, 2], offsets: [-50, 50, 150], kinks: [0, 100], base: 0, position: clamp)
        XCTAssertEqual(path.times, [0, 0.5, 1, 1.5, 2])
        XCTAssertEqual(path.values, [0, 0, 50, 100, 100])

        let shifted = LoomGlideFollow.keyframes(times: [0, 1], offsets: [0, 10], origin: 90, kinks: [100], base: 90, position: clamp)
        XCTAssertEqual(shifted.times, [0, 1])
        XCTAssertEqual(shifted.values, [0, 10])

        let held = LoomGlideFollow.keyframes(times: [0, 1, 2], offsets: [0, 10, 20], kinks: [], base: 5) { $0 == 10 ? nil : $0 }
        XCTAssertEqual(held.values, [-5, -5, 15])
    }

    func testFollowerInstallsKeepsShiftsAndStops() throws {
        let content = CALayer()
        let layer = CALayer()
        content.addSublayer(layer)
        let follower = LoomGlideFollower(key: "follow")
        XCTAssertEqual(follower.follow(layer, times: [10, 11], values: [0, 0.001], base: 0, content: content), .stopped)
        XCTAssertNil(layer.animation(forKey: "follow"))

        XCTAssertEqual(follower.follow(layer, times: [10, 10.5, 11], values: [0, 20, 40], base: 100, content: content), .installed)
        let glide = try XCTUnwrap(layer.animation(forKey: "follow") as? CAKeyframeAnimation)
        XCTAssertTrue(glide.isAdditive)
        XCTAssertEqual(glide.fillMode, .both)
        XCTAssertEqual(glide.beginTime, 10)
        XCTAssertEqual(glide.duration, 1)
        XCTAssertEqual(glide.keyTimes?.map(\.doubleValue), [0, 0.5, 1])
        XCTAssertEqual(follower.follow(layer, times: [10, 10.5, 11], values: [0, 20, 40], base: 100, content: content), .kept)

        XCTAssertEqual(follower.follow(layer, times: [10, 10.5, 11], values: [-10, 10, 30], base: 110, content: content), .shifted)
        let shift = try XCTUnwrap(layer.animation(forKey: "follow.shift") as? CABasicAnimation)
        XCTAssertEqual((shift.fromValue as? NSValue)?.pointValue, NSPoint(x: 0, y: -10))
        XCTAssertEqual(shift.beginTime, 10)

        XCTAssertEqual(follower.follow(layer, times: [10, 11], values: [0, 5], base: 0, content: content), .installed)
        XCTAssertNil(layer.animation(forKey: "follow.shift"))
        follower.stop(layer)
        XCTAssertNil(layer.animation(forKey: "follow"))
        XCTAssertTrue(follower.isEmpty)
    }

    func testHostedKeyframesRunADocumentTimelineOnAHostLayer() throws {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 36, height: 36)
        XCTAssertTrue(LoomHostedKeyframes.run(record(["y": .list([.double(30), .double(-4), .double(0)]), "times": .list([.double(0), .double(0.4), .double(1)]),
                                                      "duration": .double(0.2), "timelineCurve": .string("easeOut")]), on: layer, key: "move"))
        let move = try XCTUnwrap(layer.animation(forKey: "move") as? CAKeyframeAnimation)
        XCTAssertEqual(move.keyPath, "position")
        XCTAssertTrue(move.isAdditive)
        XCTAssertEqual(move.values?.compactMap { ($0 as? NSValue)?.pointValue.y }, [30, -4, 0])
        XCTAssertEqual(move.keyTimes?.map(\.doubleValue), [0, 0.4, 1])
        XCTAssertEqual(move.timingFunction, CAMediaTimingFunction(name: .easeOut))
        XCTAssertNil(move.timingFunctions)
        XCTAssertEqual(move.duration, 0.2)

        var finished = false
        XCTAssertTrue(LoomHostedKeyframes.run(record(["opacity": .list([.double(0.8), .double(0)]), "duration": .double(0.2), "curve": .string("easeOut"), "keep": .bool(true)]),
                                              on: layer, key: "opacity", completion: { finished = true }))
        let fade = try XCTUnwrap(layer.animation(forKey: "opacity") as? CAKeyframeAnimation)
        XCTAssertFalse(fade.isRemovedOnCompletion)
        XCTAssertEqual(fade.fillMode, .forwards)
        XCTAssertEqual(fade.timingFunctions, [CAMediaTimingFunction(name: .easeOut)])
        fade.delegate?.animationDidStop?(fade, finished: true)
        XCTAssertTrue(finished)

        XCTAssertFalse(LoomHostedKeyframes.run(record(["opacity": .list([.double(0), .double(1)]), "duration": .double(0)]), on: layer, key: "none"))
    }

    func testHostedStrokeMaskDrawsThePathAtTheLayerScaleAndKeepsAnOwnMask() throws {
        let brush = record([
            "strokeEnd": .list([.double(0), .double(1)]), "delay": .double(0.4), "duration": .double(0.35), "curve": .string("easeIn"),
            "strokeMask": record(["path": .string("M4 6 C18 2 32 9 46 5"), "box": .double(50), "lineWidth": .double(18)])
        ])
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 25, height: 25)
        XCTAssertTrue(LoomHostedKeyframes.run(brush, on: layer, key: "brush"))
        let mask = try XCTUnwrap(layer.mask as? CAShapeLayer)
        XCTAssertEqual(mask.lineWidth, 9, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(mask.path?.boundingBoxOfPath).maxX, 23, accuracy: 0.01)
        let stroke = try XCTUnwrap(mask.animation(forKey: "brush") as? CAKeyframeAnimation)
        XCTAssertEqual(stroke.keyPath, "strokeEnd")
        XCTAssertEqual(stroke.fillMode, .backwards)
        XCTAssertGreaterThan(stroke.beginTime, mask.convertTime(CACurrentMediaTime(), from: nil) + 0.3)

        let masked = CALayer()
        masked.bounds = layer.bounds
        let own = CALayer()
        masked.mask = own
        XCTAssertFalse(LoomHostedKeyframes.run(brush, on: masked, key: "brush"))
        XCTAssertTrue(masked.mask === own)
    }

    func testPresentationEvaluatesUncommittedAndPausedAnimations() {
        let root = CALayer()
        root.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        let content = CALayer()
        content.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        root.addSublayer(content)
        let row = CALayer()
        row.frame = CGRect(x: 10, y: 100, width: 200, height: 40)
        content.addSublayer(row)

        let slide = LoomRowMotion.slide(from: CGPoint(x: 0, y: 30), duration: 0.2, timing: CAMediaTimingFunction(name: .easeOut))
        row.add(slide, forKey: "slide")
        XCTAssertEqual(LoomLayerPresentation.frame(of: row, in: root), CGRect(x: 10, y: 130, width: 200, height: 40))

        let glide = CABasicAnimation(keyPath: "position")
        glide.fromValue = NSValue(point: NSPoint(x: 0, y: -50))
        glide.toValue = NSValue(point: NSPoint(x: 0, y: -50))
        glide.isAdditive = true
        glide.duration = 10
        content.add(glide, forKey: "glide")
        XCTAssertEqual(LoomLayerPresentation.frame(of: row, in: root)?.minY, 80)
        XCTAssertEqual(LoomLayerPresentation.frame(of: row, in: root, through: content)?.minY, 130)

        let grow = CABasicAnimation(keyPath: "bounds")
        grow.fromValue = NSValue(rect: CGRect(x: 0, y: 0, width: 200, height: 40))
        grow.toValue = NSValue(rect: CGRect(x: 0, y: 0, width: 200, height: 80))
        let group = CAAnimationGroup()
        group.animations = [grow]
        group.duration = 0.2
        group.speed = 0
        group.timeOffset = 0.1
        group.fillMode = .both
        let mask = CALayer()
        mask.bounds = CGRect(x: 0, y: 0, width: 200, height: 80)
        mask.add(group, forKey: "clip")
        XCTAssertEqual(LoomLayerPresentation.shownBounds(of: mask)?.height ?? 0, 60, accuracy: 0.001)
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        mask.add(group, forKey: "clip")
        XCTAssertGreaterThan(LoomLayerPresentation.shownBounds(of: mask)?.height ?? 0, 60)
        XCTAssertLessThan(LoomLayerPresentation.shownBounds(of: mask)?.height ?? 0, 80)
    }
}
