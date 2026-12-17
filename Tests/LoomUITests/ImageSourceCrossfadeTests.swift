import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ImageSourceCrossfadeTests: XCTestCase {
    private func layer(_ view: LoomView, _ id: String) -> CALayer? {
        var found: CALayer?
        view.runtime.root.forEachDescendant { element in
            if found == nil, element.kind == .image, element.style.id == id { found = element.renderObject as? CALayer }
        }
        return found
    }

    private func view(_ images: FakeImageSource) throws -> LoomView {
        _ = NSApplication.shared
        let doc = try LoomCompiler.compile("""
        state active = false
        ZStack {
            Image(active ? "peer:action:active" : "peer:action:normal").frame(width: 40, height: 40).crossfade(0.3).id("art")
            Image(active ? "peer:mask:active" : "peer:mask:normal").frame(width: 40, height: 40).id("mask")
        }
        """)
        let view = LoomView(document: doc, frame: NSRect(x: 0, y: 0, width: 100, height: 100), images: images)
        view.updateNow()
        return view
    }

    func testHostImageNameChangeCrossfadesOnlyWithTheModifier() throws {
        let images = FakeImageSource()
        let view = try view(images)
        let art = try XCTUnwrap(layer(view, "art"))
        let mask = try XCTUnwrap(layer(view, "mask"))
        XCTAssertNil(art.animation(forKey: "contents"))
        XCTAssertNil(mask.animation(forKey: "contents"))
        view.runtime.set("active", .bool(true))
        view.updateNow()
        XCTAssertTrue(art.contents as AnyObject? === FakeImageSource.image("peer:action:active"))
        let fade = try XCTUnwrap(art.animation(forKey: "contents") as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.3, accuracy: 0.0001)
        XCTAssertNil(mask.animation(forKey: "contents"))
    }

    func testAsynchronousHostImageCrossfadesWhenItArrives() throws {
        let images = FakeImageSource()
        let view = try view(images)
        let art = try XCTUnwrap(layer(view, "art"))
        images.synchronous = false
        view.runtime.set("active", .bool(true))
        view.updateNow()
        XCTAssertNil(art.animation(forKey: "contents"))
        let load = try XCTUnwrap(images.loads.last { $0.name == "peer:action:active" })
        load.update(FakeImageSource.image("peer:action:active"), false)
        let fade = try XCTUnwrap(art.animation(forKey: "contents") as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.3, accuracy: 0.0001)
        art.removeAnimation(forKey: "contents")
        load.update(FakeImageSource.image("peer:action:active"), false)
        XCTAssertNil(art.animation(forKey: "contents"))
    }
}
