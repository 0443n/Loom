import AppKit
import XCTest
import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class InterfaceScaleTests: XCTestCase {
    func testLogicalViewportAndDevicePixels() {
        for backing: CGFloat in [1, 2] {
            for percent in [100, 110, 125, 150, 175, 200] {
                let scale = LoomInterfaceScale(percent: percent, backing: backing)
                XCTAssertEqual(scale.viewport(CGSize(width: 800, height: 600)).width * scale.factor, 800, accuracy: 0.0001)
                XCTAssertEqual(scale.pixel * scale.density, 1, accuracy: 0.0001)
                XCTAssertEqual(scale.points(13) * backing, (13 * backing * CGFloat(percent) / 100).rounded())
                XCTAssertEqual(scale.stroke(1 / backing) * scale.density, 1, accuracy: 0.0001)
                XCTAssertEqual(scale.points(-7.5), -scale.points(7.5))
            }
        }
    }

    func testAutomaticUsesDisplayPointsAndCapsMinimum() {
        XCTAssertEqual(LoomInterfaceScale(percent: 0, backing: 2, display: CGSize(width: 1440, height: 900)).factor, 1)
        XCTAssertEqual(LoomInterfaceScale(percent: 0, backing: 1, display: CGSize(width: 1920, height: 1200)).factor, 1.25)
        let scale = LoomInterfaceScale(percent: 200, backing: 2)
        XCTAssertEqual(scale.minimum(CGSize(width: 380, height: 550), available: CGSize(width: 1280, height: 720)), CGSize(width: 760, height: 720))
    }

    func testLiveRelayoutPreservesStateAndScroll() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = try XCTUnwrap(window.contentView)
        root.wantsLayer = true
        root.autoresizesSubviews = true
        let view = LoomView(document: try LoomCompiler.compile("""
        state label = "Initial"
        ScrollView {
            VStack(spacing: 0) {
                Text(label).font(size: 13).id("label")
                Divider().id("separator")
                Divider().frame(height: 0.5).id("hairline")
                for i in range(60) { Text("Row \\(i)").frame(height: 40).fillWidth() }
            }.fillWidth()
        }.id("scroll")
        """), frame: root.bounds)
        view.autoresizingMask = [.width, .height]
        root.addSubview(view)
        let controller = LoomWindowScale()
        controller.install(on: window, percent: 100) { _ in .zero }
        controller.attach(view, to: window)
        view.runtime.set("label", .string("Retained"))
        view.updateNow()
        let scroll = try XCTUnwrap(view.element(id: "scroll"))
        scroll.scrollOffset.y = 140
        let label = try XCTUnwrap(view.element(id: "label"))
        for percent in [125, 200, 110, 100] {
            let before = view.renderPasses
            controller.setPercent(percent)
            let metrics = controller.metrics(for: window)
            XCTAssertEqual(view.frame.width, 800 / metrics.factor, accuracy: 0.01)
            XCTAssertEqual(scroll.frame.width, view.bounds.width, accuracy: 0.01)
            XCTAssertEqual(view.layoutEngine.scale, metrics.density)
            XCTAssertEqual(view.textSystem.scale, metrics.density)
            XCTAssertEqual(view.renderer.grid.stroke(0.5) * metrics.density, 1, accuracy: 0.001)
            let hairline = try XCTUnwrap(view.element(id: "hairline"))
            XCTAssertEqual(view.element(id: "separator")?.frame.height, 1)
            XCTAssertEqual(hairline.frame.height, 0.5)
            let ink = try XCTUnwrap(hairline.renderObject as? CALayer)
            XCTAssertEqual(ink.bounds.height * metrics.density, 1, accuracy: 0.001)
            XCTAssertEqual(scroll.scrollOffset.y, 140, accuracy: 0.01)
            XCTAssertEqual(label.style.text, "Retained")
            XCTAssertGreaterThan(view.renderPasses, before)
            let point = view.convert(CGPoint(x: 40, y: 30), to: nil)
            XCTAssertEqual(point.x, 40 * metrics.factor, accuracy: 0.01)
            controller.setPercent(percent)
            XCTAssertEqual(view.renderPasses, before + 1)
            window.setContentSize(CGSize(width: 960, height: 720))
            XCTAssertEqual(view.frame.width, 960 / metrics.factor, accuracy: 0.01)
            XCTAssertEqual(view.frame.height, 720 / metrics.factor, accuracy: 0.01)
            window.setContentSize(CGSize(width: 800, height: 600))
        }
    }

    func testSliderTracksTheOriginalDragAcrossRelayout() throws {
        for rtl in [false, true] {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let root = try XCTUnwrap(window.contentView)
            let controller = LoomWindowScale()
            controller.install(on: window, percent: 100) { _ in .zero }
            let view = LoomView(document: try LoomCompiler.compile("""
            state value = 0
            Slider(value, min: 0, max: 6, lineWidth: 5, step: 1).onChange { value = round(newValue) }.frame(width: 240, height: 22).id("scale")
            """), frame: root.bounds)
            if rtl { view.userInterfaceLayoutDirection = .rightToLeft }
            view.autoresizingMask = [.width, .height]
            root.addSubview(view)
            controller.attach(view, to: window)
            view.updateNow()
            let rect = view.rect(of: try XCTUnwrap(view.element(id: "scale")))
            func event(_ type: NSEvent.EventType, _ fraction: CGFloat) throws -> NSEvent {
                let location = CGPoint(x: rect.minX + rect.width * (rtl ? 1 - fraction : fraction), y: root.frame.height - rect.midY)
                return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            view.mouseDown(with: try event(.leftMouseDown, 0.1))
            view.mouseDragged(with: try event(.leftMouseDragged, 0.5))
            view.updateNow()
            XCTAssertEqual(view.runtime.value(of: "value")?.asDouble, 3)
            controller.setPercent(125)
            view.mouseDragged(with: try event(.leftMouseDragged, 0.99))
            view.updateNow()
            XCTAssertEqual(view.runtime.value(of: "value")?.asDouble, 6)
            controller.setPercent(200)
            view.mouseDragged(with: try event(.leftMouseDragged, 0.15))
            view.mouseUp(with: try event(.leftMouseUp, 0.15))
            view.updateNow()
            XCTAssertEqual(view.runtime.value(of: "value")?.asDouble, 1)
        }
    }

    func testTwoWindowsScaleNativeFieldsAndRestoreMinimums() throws {
        let frame = CGRect(x: 10, y: 20, width: 540, height: 420)
        let windows = (0..<2).map { _ in NSWindow(contentRect: frame, styleMask: [.resizable, .borderless], backing: .buffered, defer: false) }
        let controller = LoomWindowScale()
        let available = CGRect(x: 0, y: 0, width: 1440, height: 900)
        controller.install(on: windows[0], percent: 100) { _ in available }
        let doc = try LoomCompiler.compile("""
        state draft = "Retained"
        VStack {
            TextField("Type", text: $draft).lineLimit(4).fillWidth().id("editor")
            Spacer()
        }
        """)
        let fields = try windows.map { window in
            window.isReleasedWhenClosed = false
            let root = try XCTUnwrap(window.contentView)
            root.autoresizesSubviews = true
            let view = LoomView(document: doc, frame: root.bounds)
            view.autoresizingMask = [.width, .height]
            root.addSubview(view)
            controller.attach(view, to: window)
            controller.setMinimum(CGSize(width: 380, height: 400), for: window)
            view.updateNow()
            let field = try XCTUnwrap(view.textField(for: XCTUnwrap(view.element(id: "editor"))))
            return (field, field.convert(field.bounds, to: nil).height)
        }
        controller.setPercent(200)
        for (field, height) in fields {
            XCTAssertEqual(field.stringValue, "Retained")
            XCTAssertEqual(field.convert(field.bounds, to: nil).height, height * 2, accuracy: 1)
            XCTAssertEqual(field.window?.minSize, CGSize(width: 760, height: 800))
            XCTAssertGreaterThanOrEqual(field.window?.frame.width ?? 0, 760)
        }
        controller.setPercent(100)
        for window in windows {
            XCTAssertEqual(window.minSize, CGSize(width: 380, height: 400))
            window.close()
        }
    }
}
