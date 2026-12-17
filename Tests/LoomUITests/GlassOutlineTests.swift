import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class GlassOutlineTests: XCTestCase {
    private func render(_ source: String) throws -> (LoomView, NSWindow) {
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: doc, theme: LoomTheme.light, frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.updateNow()
        return (view, window)
    }

    private func layer(_ view: LoomView, id: String) throws -> LoomLayer {
        var found: Element?
        view.runtime.root.forEachDescendant { if found == nil, $0.style.id == id { found = $0 } }
        return try XCTUnwrap(found?.renderObject as? LoomLayer)
    }

    func testGlassOnAPathTakesThePathShapeAndARoundedRectDoesNot() throws {
        let (view, window) = try render("""
        VStack(spacing: 10) {
            Path("M0 0 L100 0 L100 30 L60 30 L50 40 L40 30 L0 30 Z").frame(width: 100, height: 40).glass(radius: 10, tint: "card", tintAlpha: 0.9).id("bubble")
            Rect().frame(width: 100, height: 40).glass(radius: 10).id("plain")
        }
        """)
        defer { window.close() }
        let bubble = try XCTUnwrap(try layer(view, id: "bubble").surface?.glass)
        let mask = try XCTUnwrap(bubble.root.mask as? CAShapeLayer)
        let box = try XCTUnwrap(mask.path?.boundingBoxOfPath)
        XCTAssertEqual(box.width, 100, accuracy: 0.01)
        XCTAssertEqual(box.height, 40, accuracy: 0.01)
        let flipped = bubble.root.isGeometryFlipped
        let tip = flipped ? CGPoint(x: 50, y: 1) : CGPoint(x: 50, y: 39)
        let corner = flipped ? CGPoint(x: 10, y: 5) : CGPoint(x: 10, y: 35)
        XCTAssertTrue(mask.path?.contains(tip) == true)
        XCTAssertFalse(mask.path?.contains(corner) == true)
        XCTAssertNil(bubble.root.backgroundColor)
        let plain = try XCTUnwrap(try layer(view, id: "plain").surface?.glass)
        XCTAssertNil(plain.root.mask)
    }

    func testParsedPathsAreSharedForTheSameDataAndLongDataIsNotKept() throws {
        let data = "M0 0 L100 0 L100 30 L60 30 L50 40 L40 30 L0 30 Z"
        let first = try XCTUnwrap(LoomEffects.path(data))
        let second = try XCTUnwrap(LoomEffects.path(data))
        XCTAssertTrue(first === second)
        XCTAssertEqual(first.boundingBoxOfPath, CGRect(x: 0, y: 0, width: 100, height: 40))
        let other = try XCTUnwrap(LoomEffects.path("M0 0 L10 0 L10 10 Z"))
        XCTAssertFalse(other === first)
        let long = "M0 0" + String(repeating: " L1 1", count: LoomEffects.parsedPathMaxBytes / 5 + 1)
        let longFirst = try XCTUnwrap(LoomEffects.path(long))
        let longSecond = try XCTUnwrap(LoomEffects.path(long))
        XCTAssertFalse(longFirst === longSecond)
        XCTAssertNil(LoomEffects.path("M0 0 X"))
    }
}
