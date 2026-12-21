#if DEBUG && os(macOS)
import AppKit
import CoreImage
import Metal
import QuartzCore
import XCTest
@testable import LoomUI

private final class RecordingRenderer: ValueTransformer {
    var calls: [[Any]] = []

    override func transformedValue(_ value: Any?) -> Any? {
        guard let call = value as? [Any], let name = call.first as? String else { return nil }
        calls.append(call)
        return name == "create" ? NSNumber(value: UInt64(7)) : NSNumber(value: true)
    }

    func count(_ name: String) -> Int { calls.filter { $0.first as? String == name }.count }
}

final class GPUIHostTests: XCTestCase {
    private func pixels(_ root: CALayer, side: Int) throws -> [UInt8] {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = root
        renderer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let image = try XCTUnwrap(CIImage(mtlTexture: texture, options: [.colorSpace: NSNull()]))
        let context = CIContext(mtlDevice: device, options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        let commands = try XCTUnwrap(queue.makeCommandBuffer())
        commands.commit()
        commands.waitUntilCompleted()
        let drawn = try XCTUnwrap(context.createCGImage(image, from: image.extent))
        return Array(try XCTUnwrap(drawn.dataProvider?.data) as Data)
    }

    func testTheMaskLeavesOnlyNativeRectsInBothGeometries() throws {
        for flipped in [false, true] {
            let root = CALayer()
            root.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
            root.isGeometryFlipped = flipped
            root.backgroundColor = NSColor.red.cgColor
            let native = CALayer()
            native.frame = CGRect(x: 4, y: 6, width: 10, height: 8)
            native.backgroundColor = NSColor.green.cgColor
            root.addSublayer(native)
            LoomGPUINativeMask().apply([native.frame], to: root)
            let bytes = try pixels(root, side: 40)
            var green = 0, red = 0
            for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i + 3] > 0 {
                if bytes[i + 1] > 200 { green += 1 } else { red += 1 }
            }
            XCTAssertEqual(green, 80)
            XCTAssertEqual(red, 0)
        }
    }

    func testAWindowGetsOneSurfaceBelowItsContentAndSkipsUnchangedFrames() throws {
        let renderer = RecordingRenderer()
        let before = (LoomGPUIRenderer.shared, LoomGPUIHost.enabled, LoomFrameClock.assumeVisible)
        LoomGPUIRenderer.shared = renderer
        LoomGPUIHost.enabled = true
        LoomFrameClock.assumeVisible = true
        defer { (LoomGPUIRenderer.shared, LoomGPUIHost.enabled, LoomFrameClock.assumeVisible) = before }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = try XCTUnwrap(window.contentView)
        content.wantsLayer = true
        let button = NSButton(frame: CGRect(x: 20, y: 20, width: 60, height: 30))
        content.addSubview(button)
        window.orderFrontRegardless()
        LoomGPUIHost.attach(window)
        let surface = try XCTUnwrap(LoomGPUIHost.surface(for: window))
        surface.pass()
        content.superview?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        surface.pass()
        surface.pass()
        let root = try XCTUnwrap(content.layer)
        let siblings = try XCTUnwrap(root.superlayer?.sublayers)
        let index = try XCTUnwrap(siblings.firstIndex { $0 === root })
        XCTAssertTrue(siblings[index - 1] is LoomGPUISurfaceLayer)
        XCTAssertNotNil(root.mask)
        XCTAssertTrue(content.superview?.hitTest(CGPoint(x: 30, y: 30)) === button)
        XCTAssertEqual(renderer.count("create"), 1)
        XCTAssertEqual(renderer.count("submit"), 1)
        XCTAssertEqual(surface.submissions, 1)
        window.close()
        XCTAssertEqual(renderer.count("destroy"), 1)
        XCTAssertNil(root.mask)
    }

    func testARealFrameMatchesCoreAnimationOffscreen() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["LOOM_GPUI_BUNDLE"] == nil, "needs LOOM_GPUI_BUNDLE")
        let before = (LoomGPUIHost.enabled, LoomFrameClock.assumeVisible)
        LoomFrameClock.assumeVisible = true
        defer { (LoomGPUIHost.enabled, LoomFrameClock.assumeVisible) = before }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .white
        let content = try XCTUnwrap(window.contentView)
        content.wantsLayer = true
        let box = CALayer()
        box.frame = CGRect(x: 20, y: 10, width: 60, height: 40)
        box.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        content.layer?.addSublayer(box)
        window.orderFrontRegardless()
        content.superview?.wantsLayer = true
        window.displayIfNeeded()
        CATransaction.flush()
        LoomGPUIHost.enabled = false
        let reference = try XCTUnwrap(LoomHeadless.image(of: window))
        LoomGPUIHost.enabled = true
        LoomGPUIHost.attach(window)
        let surface = try XCTUnwrap(LoomGPUIHost.surface(for: window))
        surface.pass()
        XCTAssertTrue(surface.showsFrames)
        let drawn = try XCTUnwrap(LoomHeadless.image(of: window))
        let a = Array(try XCTUnwrap(reference.dataProvider?.data) as Data), b = Array(try XCTUnwrap(drawn.dataProvider?.data) as Data)
        XCTAssertEqual(a.count, b.count)
        XCTAssertLessThan(zip(a, b).filter { abs(Int($0) - Int($1)) > 8 }.count, 200)
        XCTAssertGreaterThan(b.indices.filter { $0 % 4 == 2 && b[$0] > 200 && b[$0 - 1] < 60 }.count, 9000)
        print("PROBE submissions", surface.submissions)
        window.close()
    }
}
#endif
