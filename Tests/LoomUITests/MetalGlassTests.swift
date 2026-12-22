import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@_spi(LoomTools) @testable import LoomUI

final class MetalGlassTests: XCTestCase {
    private var saved: (Bool, () -> Bool, CGColorSpace?) = (false, { false }, nil)

    override func setUp() {
        saved = (LoomMetalGlass.enabled, LoomMetalGlass.reduceTransparency, LoomMetalGlass.workingSpace)
        LoomMetalGlass.enabled = true
        LoomMetalGlass.reduceTransparency = { false }
        LoomMetalGlass.workingSpace = nil
    }

    override func tearDown() {
        LoomMetalGlass.enabled = saved.0
        LoomMetalGlass.reduceTransparency = saved.1
        LoomMetalGlass.workingSpace = saved.2
    }

    private func requireGPU() throws {
        guard LoomShaders.isAvailable else { throw XCTSkip("Metal device and LoomUI shader library required") }
        guard #available(macOS 10.14, *), LoomMetalGlassPipelines.shared != nil else { throw XCTSkip("Metal glass pipelines unavailable") }
    }

    private static let stripes = """
    state glass = true
    state wide = false
    ZStack(alignment: .topLeading) {
        HStack(spacing: 0) {
            for i in range(20) key i {
                Rect().fill(i % 2 == 0 ? "#000000" : "#FFFFFF").frame(width: 20, height: 300)
            }
        }
        if glass {
            ZStack {}.frame(width: wide ? 240 : 200, height: 150).glass(radius: 12).offset(x: 100, y: 75).id("glass")
        }
    }.frame(width: 400, height: 300)
    """

    private func view(_ source: String = MetalGlassTests.stripes) throws -> (LoomView, NSWindow) {
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: doc, theme: LoomTheme.light, frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.updateNow()
        return (view, window)
    }

    private func layer(_ view: LoomView, id: String) -> LoomLayer? {
        var found: Element?
        view.runtime.root.forEachDescendant { if found == nil, $0.style.id == id { found = $0 } }
        return found?.renderObject as? LoomLayer
    }

    func testSourceStringMatchesTheMetalFiles() throws {
        let shaders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LoomUI/Shaders")
        XCTAssertEqual(try String(contentsOf: shaders.appendingPathComponent("LoomMetalGlass.metal"), encoding: .utf8), LoomMetalGlassSource.program)
        XCTAssertEqual(try String(contentsOf: shaders.appendingPathComponent("LoomMetalGlassPyramid.metal"), encoding: .utf8), LoomMetalGlassSource.pyramid)
        let defines = LoomMetalGlassSource.program.split(separator: "\n").filter { $0.hasPrefix("#define U_") }.map(String.init)
        let expected = MetalGlassUniforms.fields.map { "#define U_\($0.0) \($0.1)" }
        XCTAssertEqual(defines, expected)
    }

    func testMountUnmountAndReuse() throws {
        try requireGPU()
        let (view, window) = try view()
        defer { window.close() }
        let owner = try XCTUnwrap(layer(view, id: "glass"))
        let glass = try XCTUnwrap(owner.surface?.metalGlass)
        XCTAssertTrue(owner.sublayers?.first === glass.own.output)
        XCTAssertNil(owner.surface?.glass)
        XCTAssertNil(owner.surface?.hostedGlass)
        XCTAssertEqual(view.renderer.drawMetalGlass(still: true), 1)
        XCTAssertNotNil(glass.own.output.contents)
        XCTAssertGreaterThan(glass.own.output.frame.width, 200)
        XCTAssertEqual(view.renderer.drawMetalGlass(still: false), 1)
        XCTAssertEqual(view.renderer.drawMetalGlass(still: false), 0)
        view.runtime.set("wide", .bool(true))
        view.updateNow()
        XCTAssertTrue(owner.surface?.metalGlass === glass)
        XCTAssertEqual(view.renderer.drawMetalGlass(still: false), 1)
        view.runtime.set("glass", .bool(false))
        view.updateNow()
        XCTAssertNil(glass.own.output.superlayer)
        XCTAssertTrue(view.renderer.metalGlass.isEmpty)
        view.runtime.set("glass", .bool(true))
        view.updateNow()
        let again = try XCTUnwrap(layer(view, id: "glass"))
        XCTAssertNotNil(again.surface?.metalGlass)
        XCTAssertFalse(view.renderer.metalGlass.isEmpty)
    }

    func testFallsBackWhenTransparencyIsReduced() throws {
        try requireGPU()
        LoomMetalGlass.reduceTransparency = { true }
        let (view, window) = try view()
        defer { window.close() }
        let owner = try XCTUnwrap(layer(view, id: "glass"))
        XCTAssertNil(owner.surface?.metalGlass)
        XCTAssertTrue(view.renderer.metalGlass.isEmpty)
    }

    func testRimRefractsTheStripes() throws {
        try requireGPU()
        let image: CGImage = try LoomView.withSoftwareSnapshot {
            let (view, window) = try view()
            defer { window.close() }
            return try XCTUnwrap(view.snapshotImage(scale: 2))
        }
        let w = image.width, h = image.height
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: LoomRasterSpace.sRGB,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = try XCTUnwrap(ctx.makeImage()?.dataProvider?.data as Data?)
        func red(_ x: Int, _ y: Int) -> Int { Int(px[(y * w + x) * 4]) }
        let y = 300
        XCTAssertEqual(red(20, y), 0)
        XCTAssertEqual(red(60, y), 255)
        let inside = (230...570).map { red($0, y) }
        XCTAssertGreaterThan(inside.min() ?? 0, 120)
        XCTAssertLessThan(inside.max() ?? 255, 255)
        let rim = (202...232).map { red($0, y) }
        let core = (380...410).map { red($0, y) }
        XCTAssertGreaterThan((rim.max() ?? 0) - (rim.min() ?? 0), 10)
        XCTAssertGreaterThan((core.max() ?? 0) - (core.min() ?? 0), 5)
        let flatBand = (202...232).map { x -> Int in ((x / 2) / 20) % 2 == 0 ? 0 : 255 }
        XCTAssertNotEqual(rim.map { $0 > 200 }, flatBand.map { $0 > 200 })
    }
}

final class MetalGlassCostTests: XCTestCase {
    func testFrameCost() throws {
        guard LoomShaders.isAvailable, #available(macOS 10.14, *), LoomMetalGlassPipelines.shared != nil else { throw XCTSkip("Metal glass pipelines unavailable") }
        let enabled = LoomMetalGlass.enabled, reduce = LoomMetalGlass.reduceTransparency
        LoomMetalGlass.enabled = true
        LoomMetalGlass.reduceTransparency = { false }
        defer {
            LoomMetalGlass.enabled = enabled
            LoomMetalGlass.reduceTransparency = reduce
        }
        for rows in [0, 400] {
            let doc = try Document(data: LoomCompiler.compile("""
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    for i in range(\(rows)) key i {
                        HStack(spacing: 2) { Rect().fill(.accent).frame(width: 30, height: 1); Text("row \\(i)").font(.caption) }
                    }
                }
                HStack(spacing: 0) {
                    for i in range(20) key i { Rect().fill(i % 2 == 0 ? "#000000" : "#FFFFFF@0.5").frame(width: 20, height: 300) }
                }
                ZStack {}.frame(width: 200, height: 150).glass(radius: 12).offset(x: 100, y: 75).id("glass")
            }.frame(width: 400, height: 300)
            """).encoded())
            let view = LoomView(document: doc, theme: LoomTheme.light, frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            view.updateNow()
            defer { window.close() }
            let group = try XCTUnwrap(view.renderer.metalGlass.groups.values.first)
            view.renderer.drawMetalGlass(still: false)
            let n = 60
            var capture = 0.0, gpu = 0.0, total = 0.0, idle = 0.0
            for _ in 0..<n {
                group.dirty = true
                let t = CACurrentMediaTime()
                XCTAssertEqual(view.renderer.drawMetalGlass(still: false), 1)
                total += CACurrentMediaTime() - t
                capture += group.lastCaptureSeconds
                gpu += group.lastGPUSeconds
                let i = CACurrentMediaTime()
                XCTAssertEqual(view.renderer.drawMetalGlass(still: false), 0)
                idle += CACurrentMediaTime() - i
            }
            print(String(format: "metal glass cost rows=%d copied=%d layers: redraw %.2f ms (capture %.2f ms, glass passes %.2f ms), unchanged-frame check %.3f ms",
                         rows, group.lastCopiedLayers, total * 1000 / Double(n), capture * 1000 / Double(n), gpu * 1000 / Double(n), idle * 1000 / Double(n)))
        }
    }
}

final class MetalLensTests: XCTestCase {
    func testSegmentsLensLiftsAMetalGlassLens() throws {
        guard LoomShaders.isAvailable, #available(macOS 10.14, *), LoomMetalGlassPipelines.shared != nil else { throw XCTSkip("Metal glass pipelines unavailable") }
        let saved = (LoomMetalGlass.enabled, LoomMetalGlass.reduceTransparency, LoomSegmentsLens.enabled, LoomSelectionLens.reduceMotion)
        LoomMetalGlass.enabled = true
        LoomMetalGlass.reduceTransparency = { false }
        LoomSegmentsLens.enabled = { true }
        LoomSelectionLens.reduceMotion = { false }
        defer {
            LoomMetalGlass.enabled = saved.0
            LoomMetalGlass.reduceTransparency = saved.1
            LoomSegmentsLens.enabled = saved.2
            LoomSelectionLens.reduceMotion = saved.3
        }
        let source = """
        state tab = 0
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                for i in range(24) key i { Rect().fill(i % 2 == 0 ? "#1E6FD9" : "#F2B705").frame(width: 20, height: 160) }
            }
            HStack {
                Segments(titles: ["Chats", "Calls", "Saved"], binding: $tab).id("tabs")
            }.padding(8).glass(radius: 22).offset(x: 60, y: 50)
        }.frame(width: 480, height: 160)
        """
        let view = LoomView(document: try LoomCompiler.compile(source), theme: LoomTheme.light, frame: NSRect(x: 0, y: 0, width: 480, height: 160))
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        view.updateNow()
        let segments = try XCTUnwrap(view.element(id: "tabs")?.renderObject as? SegmentsLayer)
        let layers = try XCTUnwrap(segments.lens.layers)
        XCTAssertFalse(layers.hasSurface)
        let slot = segments.slotFrames[1]
        segments.lens.render(selection: slot, lifted: true, animation: .immediate)
        let metal = try XCTUnwrap(layers.metal)
        metal.draw()
        XCTAssertTrue(layers.hasSurface)
        XCTAssertGreaterThan(metal.draws, 0)
        XCTAssertNotNil(metal.output.contents)
        XCTAssertEqual(metal.output.opacity, 1)
        XCTAssertGreaterThan(metal.output.frame.width, slot.width)
        segments.lens.render(selection: slot, lifted: false, animation: .immediate)
        metal.draw()
        XCTAssertEqual(metal.output.opacity, 0)
        XCTAssertFalse(layers.hasSurface)
        if let dir = ProcessInfo.processInfo.environment["LOOM_METAL_GLASS_DEMO"] {
            let image: CGImage? = LoomView.withSoftwareSnapshot {
                segments.lens.render(selection: slot, lifted: true, animation: .immediate)
                return view.snapshotImage(scale: 2)
            }
            let url = URL(fileURLWithPath: dir).appendingPathComponent("segments-lens.png")
            if let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) { try png.write(to: url) }
        }
    }
}
