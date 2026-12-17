import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class SelectionMaterialTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.contentView = nil; $0.close() }
        windows = []
        super.tearDown()
    }

    private func freshKey(dark: Bool) -> LoomMaterialKey {
        let key = LoomMaterialKey(material: LoomMaterialTemplates.selectionRaw, dark: dark, reduced: false)
        LoomMaterialTemplates.cache[key] = nil
        LoomMaterialTemplates.missing.remove(key)
        return key
    }

    func testTheSelectionMaterialClonesInBothAppearances() throws {
        try XCTSkipIf(LoomMaterialTemplates.reduceTransparency())
        for dark in [false, true] {
            let layer = try XCTUnwrap(LoomMaterialTemplates.clone(freshKey(dark: dark)), "dark=\(dark)")
            XCTAssertTrue(layer.backgroundColor != nil || layer.sublayers?.isEmpty == false, "dark=\(dark)")
        }
    }

    func testASelectionBackdropMountsItsMaterialLayer() throws {
        try XCTSkipIf(LoomMaterialTemplates.reduceTransparency())
        _ = freshKey(dark: false)
        let source = "ZStack { Circle().backdrop(material: \"selection\", appearance: \"light\").cornerRadius(15).frame(width: 30, height: 30).id(\"m\") }"
        let view = LoomView(document: try LoomCompiler.compile(source), frame: NSRect(x: 0, y: 0, width: 60, height: 60))
        view.trust = .app
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 60), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        view.updateNow()
        let layer = try XCTUnwrap(view.element(id: "m")?.renderObject as? LoomLayer)
        let material = try XCTUnwrap(layer.surface?.material)
        let backdrop = try XCTUnwrap(material.backdrop)
        XCTAssertTrue(backdrop.superlayer === material.root)
        XCTAssertEqual(backdrop.bounds.size, CGSize(width: 30, height: 30))
    }
}
