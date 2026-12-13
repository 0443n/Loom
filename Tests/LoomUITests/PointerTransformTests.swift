#if DEBUG || LOOM_TEST_CLOCK
import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class PointerTransformTests: XCTestCase {
    @MainActor func testInputCompositionAndReturnWithoutLayout() throws {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { throw XCTSkip("Tests animated pointer motion") }
        let source = """
        state offset = 5
        state active = true
        ZStack {
            Rect().fill("blue").frame(width: 100, height: 64)
                .pointerTransform(reference: "tile", pitch: 6, yaw: 6, perspective: 800, translateZ: 3, scale: 1.03)
                .transform(matrix: [1,0,0,1,offset,0]).id("face")
            Text("Title").pointerTransform(active ? ["reference": "tile", "parallaxX": 4, "parallaxY": 4, "returnSpring": 0] : null).id("title")
        }.frame(width: 100, height: 64).id("tile")
        """
        let document = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: 100, height: 64), trust: .app, rendersInitially: false)
        let clock = try XCTUnwrap(LoomTestAnimationClock(view: view, framesPerSecond: 120))
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        let face = try XCTUnwrap(view.element(id: "face")?.renderObject as? LoomLayer)
        let title = try XCTUnwrap(view.element(id: "title")?.renderObject as? LoomLayer)
        let metrics = view.metrics
        let timestamp = clock.time
        let move = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: view.convert(CGPoint(x: 75, y: 48), to: nil), modifierFlags: [], timestamp: timestamp, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        view.mouseMoved(with: move)
        XCTAssertEqual(view.frameClock?.subscriberCount, 1)
        for _ in 0..<240 { clock.advance() }
        XCTAssertEqual(view.frameClock?.subscriberCount, 0)
        XCTAssertEqual(view.metrics.measures, metrics.measures)
        XCTAssertEqual(view.metrics.evaluations, metrics.evaluations)
        XCTAssertEqual(title.transform.m41, 2, accuracy: 0.001)
        XCTAssertEqual(title.transform.m42, 2, accuracy: 0.001)
        var pose = CATransform3DIdentity
        pose.m34 = -1.0 / 800
        pose = CATransform3DRotate(pose, -3 * .pi / 180, 1, 0, 0)
        pose = CATransform3DRotate(pose, 3 * .pi / 180, 0, 1, 0)
        pose = CATransform3DTranslate(pose, 0, 0, 3)
        pose = CATransform3DScale(pose, 1.03, 1.03, 1)
        XCTAssertTrue(CATransform3DEqualToTransform(face.transform, CATransform3DConcat(pose, CATransform3DMakeTranslation(5, 0, 0))))
        view.runtime.set("offset", .int(12))
        view.runtime.set("active", .bool(false))
        view.updateNow()
        XCTAssertTrue(CATransform3DEqualToTransform(face.transform, CATransform3DConcat(pose, CATransform3DMakeTranslation(12, 0, 0))))
        XCTAssertTrue(CATransform3DIsIdentity(title.transform))
        view.mouseExited(with: move)
        clock.advance()
        XCTAssertNotEqual(face.transform.m34, 0)
        for _ in 0..<240 { clock.advance() }
        XCTAssertEqual(view.frameClock?.subscriberCount, 0)
        XCTAssertTrue(CATransform3DEqualToTransform(face.transform, CATransform3DMakeTranslation(12, 0, 0)))
    }

    @MainActor func testPointerFramesReplayBitForBit() throws {
        guard #available(macOS 10.15, *) else { throw XCTSkip("Metal readback requires macOS 10.15") }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { throw XCTSkip("Tests animated pointer motion") }
        let source = """
        ZStack {
            Rect().fill("blue").frame(width: 60, height: 40).pointerTransform(reference: "tile", pitch: 18, yaw: 22, perspective: 200)
            Circle().fill("red").frame(width: 12, height: 12).pointerTransform(reference: "tile", parallaxX: 8, parallaxY: 8)
        }.frame(width: 80, height: 60).id("tile")
        """
        let document = try LoomCompiler.compile(source)
        func record() throws -> [[UInt8]] {
            let size = CGSize(width: 80, height: 60)
            let view = LoomView(document: document, frame: CGRect(origin: .zero, size: size), trust: .app, rendersInitially: false)
            let probe = try SurfacePixelProbe(size: size, scale: 1)
            probe.root.addSublayer(try XCTUnwrap(view.layer))
            let clock = try XCTUnwrap(LoomTestAnimationClock(view: view, framesPerSecond: 120))
            var samples = [[UInt8]]()
            for i in 0..<120 {
                if i < 64 { view.renderer.pointerTransforms?.move(to: CGPoint(x: 8 + i, y: 50 - i / 2)) }
                if i == 64 { view.renderer.pointerTransforms?.move(to: nil) }
                clock.advance()
                if i % 8 == 0 { samples.append(try probe.pixels()) }
            }
            return samples
        }
        let frames = try record()
        XCTAssertGreaterThan(Set(frames).count, 8)
        XCTAssertTrue(try record() == frames)
        if let directory = ProcessInfo.processInfo.environment["LOOM_PIXEL_PROOF"] {
            for (index, frame) in frames.enumerated() {
                try Data(frame).write(to: URL(fileURLWithPath: directory).appendingPathComponent("pointer-\(index * 8).bgra"))
            }
        }
    }
}
#endif
