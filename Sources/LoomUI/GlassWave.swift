import AppKit
import IOSurface
import LoomCore
import Metal

public enum LoomGlassWaves {
    public static var enabled: () -> Bool = { LoomControlLens.enabled() }
}

struct LoomGlassWavePipelines {
    let crests: MTLComputePipelineState
    let content: MTLRenderPipelineState
    let multiply: MTLRenderPipelineState
    let mask: MTLRenderPipelineState
    let displacement: MTLRenderPipelineState
}

enum LoomGlassWaveMode: Float {
    case plain = 0, glass = 1, flat = 2
}

enum LoomGlassWaveDrawing {
    static let sampleCount = 128
    static let displacementAmount: Float = 32
    static let style: [Float] = [0.35, 0.5, 0, 0, 0.55, 0.5, 0, 0, 1, 0, 1, 0.3]
    static let rim: [Float] = [0.3, 1, 0.35, 0, 0.3, 1, 0.55, 0, 0.3, 1, 1, 0]

    struct Target {
        let pipeline: MTLRenderPipelineState
        let texture: MTLTexture
        let width: Int
        let height: Int
    }

    static func uniforms(colors: [Float], size: CGSize, width: Int, height: Int, mode: LoomGlassWaveMode, dark: Bool, crests: Int) -> [Float] {
        colors + style + rim + [
            Float(size.width), Float(size.height), Float(width), Float(height),
            Float(size.width * 2), Float(size.width / CGFloat(sampleCount - 1)), 0.07, Float(LoomGlassWaveSpec.shadowBlur),
            Float(LoomGlassWaveSpec.shadowDrop), dark ? 0.45 : 1, Float(LoomGlassWaveSpec.rimWidth), 20,
            10, displacementAmount, mode.rawValue, Float(3 - crests),
        ]
    }

    static func encode(_ buffer: MTLCommandBuffer, pipelines: LoomGlassWavePipelines, heights: MTLBuffer, parameters: [Float], targets: [Target], uniforms: (Target) -> [Float]) -> Bool {
        guard let kernel = buffer.makeComputeCommandEncoder() else { return false }
        kernel.setComputePipelineState(pipelines.crests)
        kernel.setBytes(parameters, length: parameters.count * MemoryLayout<Float>.size, index: 0)
        kernel.setBuffer(heights, offset: 0, index: 1)
        let threads = min(sampleCount, pipelines.crests.maxTotalThreadsPerThreadgroup)
        kernel.dispatchThreadgroups(MTLSize(width: 3, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: threads, height: 1, depth: 1))
        kernel.endEncoding()
        for target in targets {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1))
            let values = uniforms(target)
            encoder.setRenderPipelineState(target.pipeline)
            encoder.setFragmentBytes(values, length: values.count * MemoryLayout<Float>.size, index: 0)
            encoder.setFragmentBuffer(heights, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()
        }
        return true
    }
}

final class LoomGlassWaveSurface {
    let layer = LoomShaderSource()
    let frames = LoomShaderFrames()

    func clear() {
        frames.removeAll()
        layer.contents = nil
    }
}

final class LoomGlassWaveBackdrop {
    static let sourceName = "loom.glassWave.displacement"
    let container = LoomShaderSource()
    let backdrop: CALayer
    let mask = LoomGlassWaveSurface()
    let displacement = LoomGlassWaveSurface()

    static var available: Bool {
        #if arch(arm64)
        if #available(macOS 26.0, *) { return LoomGlassTemplates.available }
        #endif
        return false
    }

    init?() {
        guard let filter = LoomVariableBlur.filter("displacementMap"), let backdrop = LoomVariableBlur.backdropClass?.init() else { return nil }
        self.backdrop = backdrop
        backdrop.delegate = LoomActionlessDelegate.shared
        backdrop.setValue(1.0, forKey: "scale")
        backdrop.rasterizationScale = 1
        if let blur = LoomVariableBlur.filter("gaussianBlur") {
            blur.setValue(1.0, forKey: "inputRadius")
            backdrop.filters = [blur]
        }
        mask.layer.magnificationFilter = .linear
        backdrop.mask = mask.layer
        container.addSublayer(backdrop)
        displacement.layer.name = Self.sourceName
        displacement.layer.zPosition = -1
        displacement.layer.magnificationFilter = .linear
        container.addSublayer(displacement.layer)
        filter.setValue(Self.sourceName, forKey: "inputSourceSublayerName")
        filter.setValue(-LoomGlassWaveDrawing.displacementAmount, forKey: "inputAmount")
        filter.setValue(NSValue(point: CGPoint(x: 0.5, y: 0.5)), forKey: "inputOffset")
        container.filters = [filter]
    }

    func layout(_ bounds: CGRect, scale: CGFloat) {
        container.rasterizationScale = scale
        for layer in [container, backdrop, mask.layer, displacement.layer] { layer.frame = bounds }
    }
}

final class LoomGlassWaveMask {
    let layer = LoomShaderSource()
    let bar = CAShapeLayer()
    let overflow = CAGradientLayer()

    init() {
        let clear = CGColor(gray: 0, alpha: 0), white = CGColor(gray: 1, alpha: 1)
        bar.fillColor = white
        overflow.colors = [clear, clear, white, white, clear, clear]
        overflow.startPoint = CGPoint(x: 0, y: 0.5)
        overflow.endPoint = CGPoint(x: 1, y: 0.5)
        for part in [bar, overflow] {
            part.delegate = LoomActionlessDelegate.shared
            layer.addSublayer(part)
        }
    }

    func layout(_ size: CGSize, spec: LoomGlassWaveSpec) {
        layer.frame = CGRect(origin: .zero, size: size)
        bar.frame = layer.frame
        let radius = min(spec.rest, size.width) / 2
        bar.path = CGPath(roundedRect: CGRect(x: 0, y: 0, width: size.width, height: spec.rest), cornerWidth: radius, cornerHeight: radius, transform: nil)
        overflow.frame = CGRect(x: 0, y: spec.rest, width: size.width, height: max(0, size.height - spec.rest))
        let edge = Double(spec.edgeInset(width: size.width))
        overflow.locations = [0, edge * 0.5, edge, 1 - edge, 1 - edge * 0.5, 1].map { NSNumber(value: $0) }
    }
}

final class GlassWaveLayer: LoomLayer {
    static let colorDuration = 0.3
    static var isActive: () -> Bool = { NSApp?.isActive ?? false }
    static var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    weak var frameDriver: LoomFrameDriver?
    private(set) var spec = LoomGlassWaveSpec()
    private(set) var model: LoomGlassWaveModel?
    private(set) var backdrop: LoomGlassWaveBackdrop?
    private(set) var multiply: LoomGlassWaveSurface?
    let content = LoomGlassWaveSurface()
    let stack = LoomShaderSource()
    private(set) var shape: LoomGlassWaveMask?
    private(set) var draws = 0
    private var rawLevel = Double.nan
    private var dark = false
    private var palette: [CGColor] = []
    private var shown: [Float] = []
    private var fade: (from: [Float], elapsed: Double)?
    private var stopFrames: (() -> Void)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var heights: MTLBuffer?

    var framesRunning: Bool { stopFrames != nil }

    override var rasterSpace: CGColorSpace {
        didSet { if rasterSpace !== oldValue { redraw() } }
    }

    var visible = false {
        didSet {
            guard visible != oldValue else { return }
            observe(visible)
            refreshFrames()
            if visible { redraw() } else { releaseSurfaces() }
        }
    }

    deinit {
        stopFrames?()
        for (center, token) in observers { center.removeObserver(token) }
    }

    func reset() {
        visible = false
        releaseSurfaces()
        model = nil
        spec = LoomGlassWaveSpec()
        rawLevel = .nan
        palette = []
        shown = []
        fade = nil
        frameDriver = nil
        installGlass(false)
        stack.removeFromSuperlayer()
        shape = nil
    }

    private var mode: LoomGlassWaveMode { spec.flat ? .flat : backdrop != nil ? .glass : .plain }
    private var animates: Bool { spec.animated && !spec.flat && Self.isActive() && !Self.reducesMotion() }

    override func configure(_ e: Element, theme: LoomTheme) {
        let next = LoomGlassWaveSpec(e.style.glassWave)
        let fresh = model == nil || next.seed != spec.seed || next.crests != spec.crests
        let changed = fresh || next != spec || theme.isDark != dark
        if fresh { model = LoomGlassWaveModel(crests: next.crests, seed: next.seed) }
        if stack.superlayer == nil {
            let mask = LoomGlassWaveMask()
            shape = mask
            stack.mask = mask.layer
            stack.addSublayer(content.layer)
            addSublayer(stack)
        }
        let resized = next.rest != spec.rest
        spec = next
        dark = theme.isDark
        let level = e.style.value
        if fresh || level != rawLevel {
            rawLevel = level
            model?.setLevel(CGFloat(level) / next.maxLevel)
        }
        installGlass(LoomGlassWaveBackdrop.available && LoomGlassWaves.enabled() && !next.flat)
        if resized || changed { place() }
        let colors = (0 ..< 2).map { i -> CGColor in
            let value = i < next.colors.count ? next.colors[i] : next.colors.first ?? .null
            return value == .null ? theme.color(e.effectiveForeground, default: "accent") : theme.color(ColorRef(value), default: "accent")
        }
        let recolored = colors != palette
        if recolored {
            let animated = !palette.isEmpty && visible && !Self.reducesMotion() && frameDriver != nil
            palette = colors
            fade = animated && !shown.isEmpty ? (shown, 0) : nil
        }
        refreshFrames()
        if changed || recolored { redraw() }
    }

    override func layoutContent() {
        place()
        redraw()
    }

    private func place() {
        guard stack.superlayer != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let box = CGRect(origin: .zero, size: bounds.size)
        for layer in [stack, content.layer] + [multiply?.layer].compactMap({ $0 }) { layer.frame = box }
        backdrop?.layout(box, scale: contentsScale)
        if box.width > 0 { shape?.layout(box.size, spec: spec) }
        CATransaction.commit()
    }

    private func installGlass(_ on: Bool) {
        guard on != (backdrop != nil) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard on, let glass = LoomGlassWaveBackdrop() else {
            backdrop?.container.removeFromSuperlayer()
            backdrop = nil
            multiply?.layer.removeFromSuperlayer()
            multiply = nil
            content.layer.compositingFilter = nil
            return
        }
        let darkening = LoomGlassWaveSurface()
        darkening.layer.compositingFilter = "multiplyBlendMode"
        stack.insertSublayer(glass.container, at: 0)
        stack.insertSublayer(darkening.layer, below: content.layer)
        content.layer.compositingFilter = "plusL"
        backdrop = glass
        multiply = darkening
        place()
    }

    private func releaseSurfaces() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for surface in [content, multiply, backdrop?.mask, backdrop?.displacement] { surface?.clear() }
        CATransaction.commit()
    }

    private func observe(_ on: Bool) {
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
        guard on else { return }
        func watch(_ center: NotificationCenter, _ name: Notification.Name) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshFrames() }))
        }
        watch(.default, NSApplication.didBecomeActiveNotification)
        watch(.default, NSApplication.didResignActiveNotification)
        watch(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
    }

    func refreshFrames() {
        let wanted = visible && model != nil && (animates || fade != nil)
        guard wanted != (stopFrames != nil) else { return }
        guard wanted, let frameDriver else {
            stopFrames?()
            stopFrames = nil
            return
        }
        stopFrames = frameDriver.loomFrames(maxFps: 0) { [weak self] seconds in self?.step(seconds) }
    }

    func step(_ seconds: Double) {
        let seconds = seconds > 0 ? min(0.05, seconds) : 1 / 60
        if animates { model?.advance(by: CGFloat(seconds)) }
        if let current = fade {
            let elapsed = current.elapsed + seconds
            fade = elapsed >= Self.colorDuration ? nil : (current.from, elapsed)
            if fade == nil { refreshFrames() }
        }
        redraw()
    }

    private func colors(in space: CGColorSpace) -> [Float] {
        let target = palette.flatMap { LoomGlassWaveLayerColor.components($0, in: space) }
        guard let fade, fade.from.count == target.count else { return target }
        let k = Float(min(1, fade.elapsed / Self.colorDuration))
        return zip(fade.from, target).map { $0 + ($1 - $0) * k }
    }

    private func redraw() {
        let size = bounds.size, scale = contentsScale
        guard visible, let model, palette.count == 2, size.width > 0, size.height > 0, scale > 0,
              let pipelines = LoomShaders.shared.glassWave, let device = LoomShaders.shared.device, let queue = LoomShaders.shared.queue else { return }
        let width = Int(ceil(size.width * scale)), height = Int(ceil(size.height * scale)), narrow = Int(ceil(size.width))
        guard width <= 8192, height <= 8192 else { return }
        if heights == nil { heights = device.makeBuffer(length: 3 * LoomGlassWaveDrawing.sampleCount * MemoryLayout<Float>.size, options: .storageModePrivate) }
        guard let heights, let buffer = queue.makeCommandBuffer() else { return }
        let space = rasterSpace
        var passes: [(LoomGlassWaveSurface, MTLRenderPipelineState, Int)] = [(content, pipelines.content, width)]
        if let backdrop, let multiply { passes += [(multiply, pipelines.multiply, width), (backdrop.mask, pipelines.mask, narrow), (backdrop.displacement, pipelines.displacement, narrow)] }
        var taken: [(surface: LoomGlassWaveSurface, index: Int, image: IOSurface)] = []
        var targets: [LoomGlassWaveDrawing.Target] = []
        for (surface, pipeline, width) in passes {
            guard let frame = surface.frames.next(width: width, height: height, space: space) else { return }
            taken.append((surface, frame.index, frame.surface))
            targets.append(.init(pipeline: pipeline, texture: frame.texture, width: width, height: height))
        }
        shown = colors(in: space)
        let colors = shown, mode = mode, dark = dark, crests = spec.crests
        guard LoomGlassWaveDrawing.encode(buffer, pipelines: pipelines, heights: heights, parameters: model.parameters(width: size.width, spec: spec), targets: targets, uniforms: {
            LoomGlassWaveDrawing.uniforms(colors: colors, size: size, width: $0.width, height: $0.height, mode: mode, dark: dark, crests: crests)
        }) else { return }
        buffer.commit()
        buffer.waitUntilScheduled()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (surface, index, image) in taken {
            surface.frames.show(index)
            surface.layer.contents = image
        }
        CATransaction.commit()
        draws += 1
    }
}

enum LoomGlassWaveLayerColor {
    static func components(_ color: CGColor, in space: CGColorSpace) -> [Float] {
        let parts = (color.converted(to: space, intent: .defaultIntent, options: nil) ?? color).components ?? []
        switch parts.count {
        case 4...: return parts.prefix(4).map { Float($0) }
        case 2: return [Float(parts[0]), Float(parts[0]), Float(parts[0]), Float(parts[1])]
        default: return [0, 0, 0, 0]
        }
    }
}
