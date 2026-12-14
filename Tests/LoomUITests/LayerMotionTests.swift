import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class LayerMotionTests: XCTestCase {
    @MainActor private func host(_ source: String, width: CGFloat = 80, height: CGFloat = 80) throws -> (LoomView, NSWindow) {
        let document = try LoomCompiler.compile(source, trust: .user)
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: width, height: height), trust: .user)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.updateNow()
        return (view, window)
    }

    @MainActor private func layer(_ view: LoomView, _ id: String) throws -> CALayer {
        try XCTUnwrap(view.element(id: id)?.renderObject as? CALayer)
    }

    private static let shine = ##"""
    state tint = "#FF0000"
    state angle = 0.25
    state fade = 1
    func spin() = [cos(angle), sin(angle), 0, 0, -sin(angle), cos(angle), 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
    ZStack(alignment: .topLeading) {
        Rect().background(tint).frame(width: 30, height: 30).id("shine")
        ZStack {
            Rect().background("#0000FF").frame(width: 10, height: 10)
            Text("x").font(size: 9)
        }.frame(width: 40, height: 40).transform(matrix: spin()).opacity(fade).offset(x: 20, y: 20).id("box")
    }
    """##

    @MainActor func testALiteralBackgroundChangeRecolorsTheLayerWithoutTheFullRender() throws {
        let (view, window) = try host(LayerMotionTests.shine)
        defer { window.close() }
        let renders = view.renderer.renders
        let motion = view.renderer.motionRenders
        let recolors = view.renderer.recolorRenders
        view.runtime.set("tint", .string("#00FF00"))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertEqual(view.renderer.motionRenders, motion + 1)
        XCTAssertEqual(view.renderer.recolorRenders, recolors + 1)
        XCTAssertEqual(try layer(view, "shine").backgroundColor, view.renderer.theme.colorOrNil(.rgba(0x00FF00FF)))
    }

    @MainActor func testAThemedBackgroundChangeStillTakesTheFullRender() throws {
        let (view, window) = try host(LayerMotionTests.shine)
        defer { window.close() }
        let renders = view.renderer.renders
        view.runtime.set("tint", .string("accent"))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders + 1)
    }

    @MainActor func testAMatrixAndOpacityChangeMovesAWholeContainerWithoutTheFullRender() throws {
        let (view, window) = try host(LayerMotionTests.shine)
        defer { window.close() }
        let renders = view.renderer.renders
        let motion = view.renderer.motionRenders
        view.runtime.set("angle", .double(1.1))
        view.runtime.set("fade", .double(0.5))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertEqual(view.renderer.motionRenders, motion + 1)
        let (fresh, freshWindow) = try host(LayerMotionTests.shine.replacingOccurrences(of: "angle = 0.25", with: "angle = 1.1").replacingOccurrences(of: "fade = 1", with: "fade = 0.5"))
        defer { freshWindow.close() }
        let moved = try layer(view, "box"), expected = try layer(fresh, "box")
        XCTAssertTrue(CATransform3DEqualToTransform(moved.transform, expected.transform))
        XCTAssertEqual(moved.opacity, expected.opacity)
        XCTAssertEqual(moved.frame, expected.frame)
    }

    @MainActor func testClearingAMatrixMovesTheContainerBackToIdentityOnTheMotionPath() throws {
        let (view, window) = try host(##"""
        state turned = true
        ZStack {
            ZStack { Rect().background("#0000FF").frame(width: 10, height: 10) }.frame(width: 40, height: 40)
                .transform(matrix: turned ? [0, 1, 0, 0, -1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1] : nil).id("box")
        }
        """##)
        defer { window.close() }
        let renders = view.renderer.renders
        XCTAssertFalse(CATransform3DIsIdentity(try layer(view, "box").transform))
        view.runtime.set("turned", .bool(false))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertTrue(CATransform3DIsIdentity(try layer(view, "box").transform))
    }

    @MainActor func testAContainerHoldingAListStillTakesTheFullRender() throws {
        let (view, window) = try host(##"""
        state fade = 1
        ZStack {
            ZStack { List { for i in range(3) key i { Text("row") } }.frame(width: 40, height: 40) }.opacity(fade).id("box")
        }
        """##)
        defer { window.close() }
        let renders = view.renderer.renders
        view.runtime.set("fade", .double(0.5))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders + 1)
        XCTAssertEqual(try layer(view, "box").opacity, 0.5)
    }

    @MainActor func testAnUpdateWithNothingChangedAfterAMotionRenderSkipsTheFullRender() throws {
        let (view, window) = try host(LayerMotionTests.shine)
        defer { window.close() }
        let renders = view.renderer.renders
        for step in 1...3 {
            view.runtime.set("angle", .double(0.25 + Double(step) * 0.1))
            view.runtime.set("tint", .string(step % 2 == 0 ? "#00FF00" : "#0000FF"))
            view.updateNow()
            view.updateNow()
        }
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertFalse(view.runtime.root.touched)
        let (fresh, freshWindow) = try host(LayerMotionTests.shine.replacingOccurrences(of: "angle = 0.25", with: "angle = 0.55").replacingOccurrences(of: "tint = \"#FF0000\"", with: "tint = \"#0000FF\""))
        defer { freshWindow.close() }
        XCTAssertTrue(CATransform3DEqualToTransform(try layer(view, "box").transform, try layer(fresh, "box").transform))
        XCTAssertEqual(try layer(view, "shine").backgroundColor, try layer(fresh, "shine").backgroundColor)
    }

    @MainActor func testAPendingTouchStillGetsTheFullRenderAfterAMotionRender() throws {
        let (view, window) = try host(LayerMotionTests.shine)
        defer { window.close() }
        let renders = view.renderer.renders
        let text = try XCTUnwrap(view.element(id: "box")?.children.last)
        var p: Element? = text
        while let x = p { x.touched = true; p = x.parent }
        view.runtime.set("tint", .string("#00FF00"))
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders)
        view.updateNow()
        XCTAssertEqual(view.renderer.renders, renders + 1)
        XCTAssertFalse(view.runtime.root.touched)
    }
}
