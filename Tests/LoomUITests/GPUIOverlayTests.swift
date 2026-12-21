#if DEBUG && os(macOS)
import AppKit
import LoomCoreAnimation
import XCTest
@testable import LoomUI

final class GPUIOverlayTests: XCTestCase {
    func testUnsupportedGradientIsVisible() {
        let overlay = LoomGPUIOverlay()
        let bounds = CGRect(x: 0, y: 0, width: 60, height: 60)
        let model = LoomStrokeLayer(bounds: bounds, stroke: .init(rect: bounds.insetBy(dx: 2, dy: 2), width: 4), end: 1)
        let paint = LoomLinearGradient(start: .zero, end: .init(x: 0, y: 1), colors: Array(repeating: NSColor.red.cgColor, count: 3))
        overlay.apply(model, paint: paint, scale: 2, rotation: .init(.rotation, .tween(0, 1), duration: 1), trim: nil, animated: false, view: nil)
        XCTAssertEqual(overlay.frame, bounds)
        XCTAssertEqual(overlay.borderColor, NSColor.magenta.cgColor)
        XCTAssertEqual(overlay.borderWidth, 2)
        XCTAssertNil(overlay.contents)
    }

    func testBackendSelectionAndReuse() throws {
        let ring = StoryRingLayer()
        ring.bounds = CGRect(x: 0, y: 0, width: 120, height: 120)
        var model = LoomStoryRingModel()
        model.upload = 0.25
        let saved = LoomFrameCommit.transaction
        defer { LoomFrameCommit.transaction = saved }
        LoomFrameCommit.transaction = .init(targetTime: 1)
        ring.apply(model)
        let overlay = try XCTUnwrap(ring.sublayers?.last)
        if ProcessInfo.processInfo.environment["LOOM_BACKEND"] == "gpui" {
            XCTAssertTrue(overlay is LoomGPUIOverlay)
            XCTAssertNil(overlay.mask)
            func pixels() throws -> Data {
                let deadline = Date(timeIntervalSinceNow: 5)
                while overlay.contents == nil && overlay.borderWidth == 0 && Date() < deadline {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
                }
                let image = try XCTUnwrap(overlay.contents) as! CGImage
                return try XCTUnwrap(image.dataProvider?.data) as Data
            }
            let arc = try pixels()
            let count = { (data: Data) in stride(from: 3, to: data.count, by: 4).filter { data[$0] > 127 }.count }
            XCTAssertTrue((150...220).contains(count(arc)))
            overlay.contents = nil
            LoomFrameCommit.transaction = .init(targetTime: 1.5)
            ring.apply(model)
            let rotated = try pixels()
            XCTAssertNotEqual(arc, rotated)
            XCTAssertEqual(count(arc), count(rotated), accuracy: 5)
            overlay.contents = nil
            model.upload = nil
            model.loading = true
            model.active = true
            ring.apply(model)
            XCTAssertTrue((680...800).contains(count(try pixels())))
            overlay.contents = nil
            LoomFrameCommit.transaction = .init(targetTime: 2.75)
            ring.apply(model)
            let dashes = try pixels()
            XCTAssertTrue((100...620).contains(count(dashes)))
            XCTAssertTrue(overlay === ring.sublayers?.last)
        } else {
            XCTAssertTrue(overlay is CAGradientLayer)
            XCTAssertTrue(overlay.mask is CAShapeLayer)
        }
        ring.reset()
        XCTAssertNil(overlay.superlayer)
    }
}
#endif
