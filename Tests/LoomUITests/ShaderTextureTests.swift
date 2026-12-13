import AppKit
import Metal
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ShaderTextureTests: XCTestCase {
    func testAdmissionAndTrust() throws {
        let source = #"MetalView("gradient", textures: [["noise": 7, "width": 4, "height": 4]])"#
        for trust in [LoomTrust.untrusted, .user] {
            XCTAssertThrowsError(try LoomCompiler.compile(source, trust: trust))
        }
        let doc = try LoomCompiler.compile(source, trust: .app)
        let view = LoomView(document: doc, frame: CGRect(x: 0, y: 0, width: 8, height: 8), trust: .user)
        XCTAssertNil((view.runtime.root.renderObject as? LoomLayer)?.shader)
        XCTAssertThrowsError(try LoomCompiler.compile(#"MetalView("gradient", textures: [[:], [:], [:]])"#, trust: .app))
        for n in [0.0, -1, 2049, .infinity, .nan, 12.5] {
            let value = Value.record(["noise": .int(5), "width": .double(n), "height": .int(10)])
            XCTAssertNil(LoomShaderTextureSpec(value))
        }
        XCTAssertNil(LoomShaderTextureSpec(.record(["asset": .string("a"), "element": .string("b")])))
        XCTAssertFalse(LoomShaderTextureSpec.valid(2048, 2048))
        XCTAssertTrue(LoomShaderTextureSpec.valid(2048, 512))
        var reservations = [LoomTextureReservation]()
        for _ in 0..<8 { reservations.append(try XCTUnwrap(LoomTextureReservation(width: 1024, height: 1024))) }
        XCTAssertNil(LoomTextureReservation(width: 1, height: 1))
        XCTAssertNil(LoomTextureReservation(width: 1, height: 1))
        reservations.removeLast()
        XCTAssertNotNil(LoomTextureReservation(width: 1024, height: 1024))
    }

    #if DEBUG || LOOM_TEST_CLOCK
    @MainActor func testIndependentSamplersLiveSubtreeAndRebinding() throws {
        guard LoomShaders.isAvailable else { throw XCTSkip("Metal device and LoomUI shader library required") }
        var document = try LoomCompiler.compile(#"""
        shader mixInputs """
        LOOM_FILL(mixInputs) {
            float2 uv = position / u.size;
            return half4(inputs.sample0(float2(uv.x + 1, 0.5)).r, inputs.sample1(uv).r, inputs.sample1(uv).b, 1);
        }
        """
        state generated = false
        state swapped = false
        HStack {
            VStack(spacing: 0) {
                Rect().fill(swapped ? "#0000FF" : "#FF0000").frame(width: 4, height: 2)
                Rect().fill("#0000FF").frame(width: 4, height: 2)
            }.frame(width: 4, height: 4).id("source")
            MetalView("mixInputs", textures: [
                generated ? ["noise": 7, "width": 2, "height": 1, "filter": "nearest", "wrap": "repeat"] : ["asset": "ramp", "filter": "nearest", "wrap": "repeat"],
                ["element": "source", "filter": "linear", "wrap": "clamp"]
            ]).frame(width: 4, height: 4).id("target")
        }
        """#, trust: .app)
        try LoomShaderBuild.embedLibrary(&document, file: "inputs.loom")
        let ctx = try XCTUnwrap(LoomShaderState.context(2, 1))
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        let ramp = try XCTUnwrap(ctx.makeImage())
        var theme = LoomTheme.light
        theme.images = { $0 == "ramp" ? ramp : nil }
        let view = LoomView(document: document, theme: theme, frame: CGRect(x: 0, y: 0, width: 8, height: 4), trust: .app, rendersInitially: false)
        let clock = try XCTUnwrap(LoomTestAnimationClock(view: view, framesPerSecond: 60))
        let shader = try XCTUnwrap((view.element(id: "target")?.renderObject as? LoomLayer)?.shader)
        let inputs = try XCTUnwrap(shader.inputs)
        let queue = try XCTUnwrap(LoomShaders.shared.queue)
        let pipeline = try XCTUnwrap(LoomShaders.shared.pipeline("mixInputs", library: shader.library))
        let target = try XCTUnwrap(LoomShaders.shared.makeTexture(width: 4, height: 4, renderTarget: true))
        let uniforms = LoomShaderState.uniforms(size: CGSize(width: 4, height: 4), scale: 1, time: 0, args: shader.args)
        func pixels() throws -> [UInt8] {
            let buffer = try XCTUnwrap(LoomShaderState.encode(queue: queue, pipeline: pipeline, target: target, uniforms: uniforms, texture: nil, inputs: shader.inputs?.bindings ?? []))
            if target.storageMode == .managed {
                let blit = try XCTUnwrap(buffer.makeBlitCommandEncoder())
                blit.synchronize(resource: target)
                blit.endEncoding()
            }
            buffer.commit()
            buffer.waitUntilCompleted()
            XCTAssertNil(buffer.error)
            var result = [UInt8](repeating: 0, count: 64)
            target.getBytes(&result, bytesPerRow: 16, from: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0)
            return result
        }
        XCTAssertEqual(inputs.bindings.compactMap { $0 }.count, 2)
        let initial = try pixels()
        XCTAssertEqual(Array(initial[0..<4]), [0, 255, 0, 255])
        XCTAssertEqual(Array(initial[12..<16]), [0, 255, 255, 255])
        XCTAssertEqual(Array(initial[48..<52]), [255, 0, 0, 255])
        let originalTexture = inputs.bindings[1]
        clock.advance()
        XCTAssertTrue(inputs.bindings[1] === originalTexture)
        view.runtime.set("swapped", .bool(true))
        clock.advance()
        XCTAssertEqual(Array(try pixels()[0..<4]), [255, 0, 0, 255])
        view.runtime.set("generated", .bool(true))
        clock.advance()
        let noise = try pixels()
        XCTAssertEqual(noise[2], 61)
        XCTAssertEqual(noise[14], 233)
        view.runtime.set("generated", .bool(false))
        clock.advance()
        view.runtime.set("generated", .bool(true))
        clock.advance()
        XCTAssertEqual(try pixels(), noise)
    }
    #endif
}
