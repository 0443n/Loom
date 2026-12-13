import AppKit
import Metal
import XCTest
@testable import LoomUI

@available(macOS 10.15, *)
final class SurfacePixelProbe {
    let root = CALayer()
    private let texture: MTLTexture
    private let queue: MTLCommandQueue
    private let renderer: CARenderer

    init(size: CGSize, scale: Int) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal device required") }
        queue = try XCTUnwrap(device.makeCommandQueue())
        let width = Int(size.width) * scale
        let height = Int(size.height) * scale
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.loomUnifiedMemory ? .shared : .managed
        texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: colorSpace, kCARendererMetalCommandQueue: queue])
        root.anchorPoint = .zero
        root.frame = CGRect(x: 0, y: 0, width: width, height: height)
        root.sublayerTransform = CATransform3DMakeScale(CGFloat(scale), CGFloat(scale), 1)
        renderer.layer = root
        renderer.bounds = root.bounds
    }

    func pixels() throws -> [UInt8] {
        let clear = try XCTUnwrap(queue.makeCommandBuffer())
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        let encoder = try XCTUnwrap(clear.makeRenderCommandEncoder(descriptor: pass))
        encoder.endEncoding()
        clear.commit()
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(root.bounds)
        renderer.render()
        renderer.endFrame()
        let barrier = try XCTUnwrap(queue.makeCommandBuffer())
        if texture.storageMode == .managed {
            let blit = try XCTUnwrap(barrier.makeBlitCommandEncoder())
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        barrier.commit()
        barrier.waitUntilCompleted()
        XCTAssertNil(barrier.error)
        let stride = texture.width * 4
        var bytes = [UInt8](repeating: 0, count: stride * texture.height)
        texture.getBytes(&bytes, bytesPerRow: stride, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        return bytes
    }
}
