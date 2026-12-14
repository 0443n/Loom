import AppKit
import Metal
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ShaderFastPathTests: XCTestCase {
    @MainActor private func host(_ source: String, trust: LoomTrust = .user, width: CGFloat = 64, height: CGFloat = 32) throws -> (LoomView, NSWindow) {
        let document = try LoomCompiler.compile(source, trust: trust)
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: width, height: height), trust: trust)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.updateNow()
        return (view, window)
    }

    @MainActor private func shader(_ view: LoomView, _ id: String) throws -> LoomShaderState {
        try XCTUnwrap((view.element(id: id)?.renderObject as? LoomLayer)?.shader)
    }

    @MainActor func testUpdatesWithoutChangesSkipTheFullRenderBesideAMetalView() throws {
        guard LoomShaders.isAvailable, LoomShaders.shared.instancePipeline("quad") != nil else { throw XCTSkip("Metal device and LoomUI shader library required") }
        let (view, window) = try host(##"""
        state label = "a"
        VStack {
            MetalView("quad", "#FF0000", instances: [["x": 4, "y": 4, "width": 4, "height": 4]]).frame(width: 16, height: 16).id("metal")
            Text(label)
        }
        """##)
        defer { window.close() }
        let state = try shader(view, "metal")
        let renders = view.renderer.renders
        let refreshes = state.refreshes
        let draws = state.draws
        view.updateNow()
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertEqual(state.refreshes, refreshes)
        view.runtime.set("label", .string("b"))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders + 1)
        XCTAssertEqual(state.draws, draws, "an unrelated change doesn't redraw the MetalView")
    }

    @MainActor func testARenderRefreshesOnlyItsOwnMetalViews() throws {
        guard LoomShaders.isAvailable, LoomShaders.shared.instancePipeline("quad") != nil else { throw XCTSkip("Metal device and LoomUI shader library required") }
        let source = ##"""
        state wide = 16
        ZStack {
            MetalView("quad", "#FF0000", instances: [["x": 4, "y": 4, "width": 4, "height": 4]]).frame(width: wide, height: 16).id("metal")
        }
        """##
        let (a, first) = try host(source)
        let (b, second) = try host(source)
        defer {
            first.close()
            second.close()
        }
        let own = try shader(a, "metal")
        let other = try shader(b, "metal")
        let refreshes = other.refreshes
        let draws = own.draws
        a.runtime.set("wide", .int(24))
        a.updateNow()
        XCTAssertEqual(own.draws, draws + 1)
        XCTAssertEqual(other.refreshes, refreshes)
    }

    @MainActor func testAGlyphAtlasResolvesItsFontOncePerThemeAndScale() throws {
        guard LoomShaders.isAvailable, LoomShaders.shared.instancePipeline("atlas") != nil else { throw XCTSkip("Metal device and LoomUI shader library required") }
        let (view, window) = try host(#"""
        state wide = 60
        state x = 4
        MetalView("atlas", instances: [["glyph": "7", "x": x, "y": 30]], textures: [["glyphs": "0123456789", "size": 28, "weight": "bold"]]).frame(width: wide, height: 40).id("target")
        """#, trust: .app, width: 80, height: 40)
        defer { window.close() }
        for _ in 0..<3 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let state = try shader(view, "target")
        XCTAssertNotNil(state.inputs?.bindings.first ?? nil)
        let resolved = LoomShaderTextures.atlasResolutions
        for step in 0..<4 {
            view.runtime.set("wide", .int(60 + step))
            view.runtime.set("x", .int(4 + step))
            view.updateNow()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(LoomShaderTextures.atlasResolutions, resolved)
        XCTAssertNotNil(state.inputs?.bindings.first ?? nil)
    }
}
