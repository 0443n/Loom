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
            var capture = 0.0, gpu = 0.0, total = 0.0, idle = 0.0, unchangedRedraws = 0
            for _ in 0..<n {
                group.dirty = true
                let t = CACurrentMediaTime()
                XCTAssertEqual(view.renderer.drawMetalGlass(still: false), 1)
                total += CACurrentMediaTime() - t
                let deadline = Date().addingTimeInterval(2)
                while group.inFlight > 0, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
                capture += group.lastCaptureSeconds
                gpu += group.lastGPUSeconds
                let i = CACurrentMediaTime()
                unchangedRedraws += view.renderer.drawMetalGlass(still: false)
                idle += CACurrentMediaTime() - i
            }
            XCTAssertLessThanOrEqual(unchangedRedraws, n / 10)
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
        func settle() {
            metal.draw()
            let deadline = Date().addingTimeInterval(2)
            while metal.inFlight > 0, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
        }
        settle()
        XCTAssertTrue(layers.hasSurface)
        XCTAssertGreaterThan(metal.draws, 0)
        XCTAssertNotNil(metal.output.contents)
        XCTAssertEqual(metal.output.opacity, 1)
        XCTAssertEqual(metal.progress, 1)
        XCTAssertGreaterThan(metal.output.frame.width, slot.width)
        segments.lens.render(selection: slot, lifted: false, animation: .immediate)
        settle()
        XCTAssertEqual(metal.progress, 0)
        XCTAssertNotNil(metal.output.contents)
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

final class MetalGlassPipelineTests: XCTestCase {
    private static func entryPoints(_ source: String) -> [String] {
        let pattern = try? NSRegularExpression(pattern: "^(?:fragment|vertex|kernel)\\s+\\w+\\s+(\\w+)\\(", options: [.anchorsMatchLines])
        let range = NSRange(source.startIndex..., in: source)
        return (pattern?.matches(in: source, range: range) ?? []).compactMap { Range($0.range(at: 1), in: source).map { String(source[$0]) } }
    }

    func testEveryGlassEntryPointIsInternal() {
        let names = Self.entryPoints(LoomMetalGlassSource.program) + Self.entryPoints(LoomMetalGlassSource.pyramid)
        XCTAssertGreaterThanOrEqual(names.count, 16)
        for name in names {
            XCTAssertTrue(LoomShaders.internalFunctions.contains(name), name)
            XCTAssertNil(LoomShaders.shared.pipeline(name), name)
        }
    }

    private static func bytes(_ image: CGImage?) -> (data: Data, row: Int)? {
        guard let image, let data = image.dataProvider?.data as Data? else { return nil }
        return (data, image.bytesPerRow)
    }

    func testOverlayOverBackdropEqualsTheComposite() throws {
        guard LoomShaders.isAvailable, #available(macOS 10.14, *), let pipelines = LoomMetalGlassPipelines.shared else { throw XCTSkip("Metal glass pipelines unavailable") }
        for dark in [false, true] {
            var scene = MetalGlassRecipe(dark: dark, tint: dark ? MetalGlassRecipe.systemBlueTint(dark: true) : nil)
                .scene(canvas: [400, 300], scale: 2, elements: [([100, 75, 200, 150], 12)])
            scene.renderOptions.targetGamma = 2.2
            let plan = try XCTUnwrap(LoomMetalGlassGroup.plan(scene, pad: 8))
            let w = plan.width, h = plan.height
            var pixels = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w where ((x + plan.originPixels[0]) / 20) % 2 == 0 {
                    let i = (y * w + x) * 4
                    pixels[i] = UInt8((x * 7) % 256)
                    pixels[i + 1] = UInt8((y * 3) % 256)
                    pixels[i + 2] = 40
                }
            }
            let d = LoomMetalGlassPipelines.surfaceDescriptor(w, h)
            d.storageMode = .managed
            let backdrop = try XCTUnwrap(pipelines.device.makeTexture(descriptor: d))
            backdrop.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
            let (surface, overlay) = try XCTUnwrap(LoomShaders.shared.makeStillTarget(width: w, height: h))
            XCTAssertEqual(surface.width, w)
            let composite = try XCTUnwrap(pipelines.render(plan, backdrop: backdrop, overlay: overlay, keepComposite: true))
            let o = try XCTUnwrap(Self.bytes(LoomShaders.readBack(overlay)))
            let c = try XCTUnwrap(Self.bytes(LoomShaders.readBack(composite)))
            var worst = 0, over1 = 0, covered = 0
            for y in 0..<h {
                for x in 0..<w {
                    let oa = Int(o.data[y * o.row + x * 4 + 3])
                    if oa > 0 { covered += 1 }
                    for k in 0..<3 {
                        let b = Int(pixels[(y * w + x) * 4 + k])
                        let expected = min(255, Int(o.data[y * o.row + x * 4 + k]) + (b * (255 - oa) + 127) / 255)
                        let e = abs(expected - Int(c.data[y * c.row + x * 4 + k]))
                        worst = max(worst, e)
                        if e > 1 { over1 += 1 }
                    }
                }
            }
            XCTAssertGreaterThan(covered, w * h / 4)
            XCTAssertLessThanOrEqual(worst, 1, "dark \(dark)")
            XCTAssertEqual(over1, 0, "dark \(dark)")
        }
    }
}

extension MetalGlassTests {
    func testNativeSegmentsDrawTheToolbarControlAndSelectOnRelease() throws {
        try requireGPU()
        let source = """
        state tab = 0
        ZStack(alignment: .topLeading) {
            Rect().fill("#FFFFFF").frame(width: 420, height: 160)
            Segments(titles: ["One", "Two", "Three"], binding: $tab, glassSize: "xl").offset(x: 100, y: 40).id("seg")
        }.frame(width: 420, height: 160)
        """
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: doc, theme: LoomTheme.light, frame: NSRect(x: 0, y: 0, width: 420, height: 160))
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.updateNow()
        let seg = try XCTUnwrap(layer(view, id: "seg") as? SegmentsLayer)
        let native = try XCTUnwrap(seg.native)
        XCTAssertEqual(seg.bounds.height, 36)
        XCTAssertEqual(seg.bounds.width, native.layout.controlSize.width, accuracy: 0.5)
        let shot = LoomView.withSoftwareSnapshot { view.snapshotImage(scale: 2) }
        let image = try XCTUnwrap(shot)
        let px = (data: try XCTUnwrap(image.dataProvider?.data as Data?), row: image.bytesPerRow)
        let pill = native.layout.pillFrames[0]
        let x = Int((100 + pill.midX) * 2), y = Int((40 + 18) * 2)
        XCTAssertLessThan(Int(px.data[y * px.row + x * 4]), 250)
        let target = native.layout.pillFrames[2]
        seg.press(at: CGPoint(x: target.midX, y: 18))
        let pick = try XCTUnwrap(seg.release(at: CGPoint(x: target.midX, y: 18)))
        XCTAssertEqual(pick.index, 2)
        XCTAssertTrue(pick.changed)
        XCTAssertEqual(native.model.releasedSelection, 2)
        window.close()
    }
}

extension MetalGlassTests {
    func testInteractivePressScalesTheGlassAndDrawsTheGlowInsteadOfStretching() throws {
        try requireGPU()
        let source = """
        ZStack(alignment: .topLeading) {
            Rect().fill("#808080").frame(width: 400, height: 300)
            ZStack {}.frame(width: 200, height: 60).glass(radius: 30, interactive: true).onTap {}.offset(x: 100, y: 120).id("press")
        }.frame(width: 400, height: 300)
        """
        let (view, window) = try self.view(source)
        defer { window.close() }
        let l = try XCTUnwrap(layer(view, id: "press"))
        let m = try XCTUnwrap(l.surface?.metalGlass)
        var clock = 100.0
        LoomMetalGlass.clock = { clock }
        defer { LoomMetalGlass.clock = nil }
        view.renderer.metalPress(l, local: CGPoint(x: 100, y: 30), tracking: true)
        view.renderer.metalPress(l, local: CGPoint(x: 160, y: 30), tracking: true)
        clock = 100.3
        view.renderer.tickMetalPress(m, layer: l)
        XCTAssertEqual(l.transform.m11, 1 + 2.25 / 200, accuracy: 2e-3)
        XCTAssertEqual(l.transform.m11, l.transform.m22, accuracy: 1e-9)
        XCTAssertEqual(l.pressTransform == nil, true)
        let st = try XCTUnwrap(m.pressState)
        XCTAssertGreaterThan(st.glowOpacity, 0)
        XCTAssertEqual(st.glowCenter.x, 160)
        view.renderer.metalPress(l, local: CGPoint(x: 160, y: 30), tracking: false)
        clock = 103
        view.renderer.tickMetalPress(m, layer: l)
        XCTAssertNil(m.pressState)
        XCTAssertTrue(CATransform3DEqualToTransform(l.transform, CATransform3DIdentity) || l.transform.m11 == 1)
    }
}

extension MetalGlassTests {
    func testClipTrueMasksTheMetalOutputToTheShape() throws {
        try requireGPU()
        let source = """
        ZStack(alignment: .topLeading) {
            Rect().fill("#808080").frame(width: 400, height: 300)
            ZStack {}.frame(width: 200, height: 100).glass(radius: 20, clip: true).offset(x: 100, y: 100).id("clipped")
            ZStack {}.frame(width: 100, height: 60).glass(radius: 20).offset(x: 20, y: 20).id("free")
        }.frame(width: 400, height: 300)
        """
        let (view, window) = try self.view(source)
        defer { window.close() }
        _ = LoomView.withSoftwareSnapshot { view.snapshotImage(scale: 2) }
        let clipped = try XCTUnwrap(layer(view, id: "clipped")?.surface?.metalGlass?.group?.output)
        let free = try XCTUnwrap(layer(view, id: "free")?.surface?.metalGlass?.group?.output)
        XCTAssertNotNil(clipped.mask)
        XCTAssertNil(free.mask)
    }
}
