import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class RadialProgressHostTests: XCTestCase {
    let background = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6)
    let foreground = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    func props(_ kind: String, progress: Double = 0) -> LoomRadialProgressProps {
        LoomRadialProgressProps(kind: kind, progress: progress, background: background, foreground: foreground)
    }

    func element(_ kind: String) throws -> RadialProgressLayer {
        let doc = try Document(data: LoomCompiler.compile("""
        ZStack { RadialProgress("\(kind)", progress: 0.4).frame(width: 40, height: 40).background("#00000099").color("#ffffff").id("r") }
        """).encoded())
        let view = LoomView(document: doc, frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        view.updateNow()
        return try XCTUnwrap(view.element(id: "r")?.renderObject as? RadialProgressLayer)
    }

    func testStandaloneLayerDrawsTheElementsRestingPictures() throws {
        for kind in ["remote", "fetching", "impossible", "play", "success", "none"] {
            let reference = try element(kind)
            let layer = LoomRadialProgressLayer()
            layer.contentsScale = reference.contentsScale
            layer.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
            var p = props(kind, progress: 0.4)
            p.imageScale = try XCTUnwrap(reference.paint).imageScale
            layer.update(p, animated: false)
            XCTAssertEqual(layer.ring.paint, reference.paint, kind)
            XCTAssertEqual(layer.ring.body.part, reference.body.part, kind)
            XCTAssertEqual(layer.ring.arc.part, reference.arc.part, kind)
            XCTAssertTrue((layer.ring.body.contents as AnyObject?) === (reference.body.contents as AnyObject?), kind)
            XCTAssertFalse(layer.isAnimating, kind)
        }
    }

    func testStandaloneRingsShareOneFrameClockPerWindow() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        content.wantsLayer = true
        window.contentView = content
        let hosts = (0..<2).map { i -> NSView in
            let view = NSView(frame: NSRect(x: CGFloat(i) * 50, y: 0, width: 40, height: 40))
            view.wantsLayer = true
            content.addSubview(view)
            return view
        }
        let rings = hosts.map { host -> LoomRadialProgressLayer in
            let ring = LoomRadialProgressLayer()
            ring.speed = 0
            ring.timeOffset = CACurrentMediaTime()
            ring.frame = host.bounds
            ring.frameView = host
            host.layer?.addSublayer(ring)
            ring.update(props("remote"), animated: true)
            return ring
        }
        XCTAssertFalse(rings[0].isAnimating)
        XCTAssertNil(RadialTicker.ticker(for: content))
        for ring in rings { ring.update(props("fetching", progress: 0.3), animated: true) }
        XCTAssertTrue(rings.allSatisfy { $0.isAnimating })
        let shared = try XCTUnwrap(RadialTicker.ticker(for: content))
        XCTAssertEqual(shared.clock?.subscriberCount, 1)
        XCTAssertNil(RadialTicker.ticker(for: hosts[0]))

        hosts[1].removeFromSuperview()
        rings[1].frameViewMovedToWindow()
        XCTAssertTrue(rings[1].isAnimating)
        let detached = try XCTUnwrap(RadialTicker.ticker(for: hosts[1]))
        XCTAssertEqual(detached.clock?.isRunning, false)
        XCTAssertEqual(shared.clock?.subscriberCount, 1)

        rings[0].ring.tick(at: rings[0].ring.horizon)
        XCTAssertFalse(rings[0].isAnimating)
        XCTAssertEqual(shared.clock?.subscriberCount, 0)
        XCTAssertEqual(rings[0].ring.arc.opacity, 1)
        XCTAssertNotNil(rings[0].ring.arc.animation(forKey: "rotation"))

        content.addSubview(hosts[1])
        rings[1].frameViewMovedToWindow()
        XCTAssertEqual(shared.clock?.subscriberCount, 1)
        rings[1].ring.tick(at: rings[1].ring.horizon)
        XCTAssertEqual(shared.clock?.subscriberCount, 0)
        window.contentView = nil
        window.close()
    }

    func testSpinningRingKeepsTurningAfterLeavingAndRejoiningTheWindow() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        content.wantsLayer = true
        window.contentView = content
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        row.wantsLayer = true
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        host.wantsLayer = true
        row.addSubview(host)
        content.addSubview(row)
        for cutout in [false, true] {
            let ring = LoomRadialProgressLayer()
            ring.frame = host.bounds
            ring.frameView = host
            host.layer?.addSublayer(ring)
            var p = props("fetching", progress: 0.3)
            p.cutout = cutout
            ring.update(p, animated: false)
            let turning = cutout ? ring.ring.cut : ring.ring.arc
            let applied = try XCTUnwrap(turning.animation(forKey: "rotation") as? CABasicAnimation)
            for leave in [host, row] {
                let parent = try XCTUnwrap(leave.superview)
                leave.removeFromSuperview()
                ring.frameViewMovedToWindow()
                CATransaction.flush()
                turning.removeAnimation(forKey: "rotation")
                parent.addSubview(leave)
                ring.frameViewMovedToWindow()
                let revived = try XCTUnwrap(turning.animation(forKey: "rotation") as? CABasicAnimation, "cutout \(cutout)")
                XCTAssertEqual(revived.beginTime, applied.beginTime)
                XCTAssertEqual(revived.fromValue as? CGFloat, applied.fromValue as? CGFloat)
            }
            ring.update(props("remote"), animated: false)
            XCTAssertNil(ring.ring.arc.animation(forKey: "rotation"))
            host.removeFromSuperview()
            row.addSubview(host)
            ring.frameViewMovedToWindow()
            XCTAssertNil(ring.ring.arc.animation(forKey: "rotation"))
            XCTAssertNil(ring.ring.cut.animation(forKey: "rotation"))
            ring.removeFromSuperlayer()
        }
        window.contentView = nil
        window.close()
    }

    func testStandaloneUpdateLeavesTheCommitToTheRunLoop() {
        let ring = LoomRadialProgressLayer()
        ring.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
        ring.frameView = NSView(frame: ring.frame)
        ring.update(props("remote"), animated: false)
        CATransaction.begin()
        CATransaction.setDisableActions(false)
        ring.update(props("play"), animated: false)
        XCTAssertFalse(CATransaction.disableActions())
        CATransaction.commit()
        XCTAssertTrue((ring.ring.body.animationKeys() ?? []).isEmpty)
        XCTAssertTrue((ring.animationKeys() ?? []).isEmpty)
    }
}
