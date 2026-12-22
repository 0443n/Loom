import AppKit
import LoomCore
import Metal
import QuartzCore

final class LoomMetalLens {
    private static let live = NSHashTable<LoomMetalLens>.weakObjects()

    static func drawAll() {
        for lens in live.allObjects { lens.draw() }
    }

    let pill = LoomLensLayers.plain()
    let output = LoomMetalGlassLayer()
    private let driver = LoomLensLayers.plain()
    private var link: LoomFrameLink?
    private var surfaces: [IOSurface] = []
    private var next = 0
    private(set) var draws = 0
    private(set) var lastSeconds = 0.0
    var scale: CGFloat = 2

    init(in host: CALayer) {
        driver.isHidden = true
        output.anchorPoint = .zero
        output.contentsGravity = .resize
        output.opacity = 0
        pill.masksToBounds = true
        for l in [driver, pill, output] { host.addSublayer(l) }
        LoomMetalLens.live.add(self)
    }

    deinit { link?.invalidate() }

    func update(frame: CGRect, progress: CGFloat, scale: CGFloat, restingTint: CGColor?, animation: LoomLensAnimation) {
        self.scale = scale
        animation.frame(driver, frame)
        animation.update(driver, key: "opacity", value: Float(progress))
        animation.frame(pill, frame)
        animation.update(pill, key: "cornerRadius", value: frame.height / 2)
        animation.update(pill, key: "opacity", value: Float(1 - progress))
        pill.backgroundColor = restingTint ?? CGColor(gray: 0, alpha: 0.08)
        DispatchQueue.main.async { [weak self] in self?.draw() }
        guard link == nil, animation.duration > 0 || progress > 0 else { return }
        let started = CACurrentMediaTime()
        link = LoomScreenFrames.shared.link(maxFps: 0) { [weak self] _ in
            guard let self else { return }
            self.draw()
            let moving = self.driver.animationKeys()?.isEmpty == false
            if !moving, CACurrentMediaTime() - started > 0.05, (self.driver.presentation() ?? self.driver).opacity <= 0 {
                self.link?.invalidate()
                self.link = nil
            }
        }
    }

    func remove() {
        link?.invalidate()
        link = nil
        for l in [driver, pill, output] {
            l.removeAllAnimations()
            l.removeFromSuperlayer()
        }
        output.contents = nil
        surfaces = []
    }

    func draw() {
        guard #available(macOS 10.14, *), let host = output.superlayer, let pipelines = LoomMetalGlassPipelines.shared else { return }
        let shown = driver.animationKeys()?.isEmpty == false ? (driver.presentation() ?? driver) : driver
        let progress = CGFloat(shown.opacity)
        let frame = shown.frame
        guard progress > 0.001, frame.width >= 2, frame.height >= 2 else {
            if output.opacity != 0 { output.opacity = 0 }
            return
        }
        var root: CALayer = host
        while let up = root.superlayer, !(up.delegate is NSView) { root = up }
        let start = CACurrentMediaTime()
        let rect = host.convert(frame, to: root)
        let scene = MetalGlassLens.scene(frame: [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)],
                                         canvas: [Double(root.bounds.width), Double(root.bounds.height)], scale: Double(scale))
        guard let plan = LoomMetalGlassGroup.plan(scene, pad: 4), let copy = LoomLayerCopy(root, presentation: !LoomMetalGlass.stills, limit: LoomLayerCopyLimit(stop: output, skipped: [], clip: plan.canvas)),
              let backdrop = pipelines.capture(copy, origin: plan.canvas.origin, width: plan.width, height: plan.height, scale: scale,
                                               background: root.backgroundColor ?? CGColor(gray: 1, alpha: 1), space: LoomRasterSpace.sRGB) else { return }
        if surfaces.count < 2 || surfaces[0].width != plan.width || surfaces[0].height != plan.height {
            surfaces = (0..<2).compactMap { _ in LoomShaders.shared.makeStillTarget(width: plan.width, height: plan.height)?.0 }
        }
        guard surfaces.count == 2,
              let target = pipelines.device.makeTexture(descriptor: LoomMetalGlassPipelines.surfaceDescriptor(plan.width, plan.height), iosurface: surfaces[next], plane: 0),
              pipelines.render(plan, backdrop: backdrop, overlay: nil, keepComposite: true, into: target) != nil else { return }
        output.contents = LoomMetalGlass.stills ? LoomShaders.readBack(target) : surfaces[next]
        next = 1 - next
        let local = host.convert(plan.canvas, from: root)
        if output.frame != local { output.frame = local }
        if output.contentsScale != scale { output.contentsScale = scale }
        output.opacity = Float(progress)
        draws += 1
        lastSeconds = CACurrentMediaTime() - start
    }
}
