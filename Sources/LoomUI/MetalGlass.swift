import AppKit
import IOSurface
import LoomCore
import Metal
import QuartzCore

final class LoomMetalGlassLayer: CALayer {
    override func action(forKey event: String) -> CAAction? { NSNull() }
}

struct LoomMetalGlassLook: Equatable {
    var dark = false
    var clear = false
    var keyWindow = true
    var interacting = false
    var tint: [Double]?
    var radius: CGFloat = 16

    func recipe(smoothness: Double) -> MetalGlassRecipe {
        MetalGlassRecipe(dark: dark, style: clear ? .clear : .regular, keyWindow: keyWindow, interacting: interacting,
                         tint: tint.map { LoomMetalGlassLook.tintMatrix($0, dark: dark) }, smoothness: smoothness)
    }

    static func tintMatrix(_ c: [Double], dark: Bool) -> MetalGlassTint {
        let blue = abs(c[0] - 0) < 0.02 && abs(c[1] - 0.533) < 0.06 && abs(c[2] - 1) < 0.02
        if blue { return MetalGlassRecipe.systemBlueTint(dark: dark, alpha: c[3]) }
        let w = MetalGlassColorMatrix.luma
        var m = [Double](repeating: 0, count: 20)
        for i in 0..<3 {
            if dark {
                m[i * 5 + 4] = c[i]
            } else {
                for k in 0..<3 { m[i * 5 + k] = c[i] * 0.4 * w[k] }
                m[i * 5 + 4] = c[i] * 0.6
            }
        }
        m[18] = c[3]
        return MetalGlassTint(matrix: m, clamp: 1.2, fillOffset: dark ? 0 : -0.5)
    }
}

public enum LoomMetalGlassSettings {
    @_spi(LoomTools) public static var enabled: Bool {
        get { LoomMetalGlass.enabled }
        set { LoomMetalGlass.enabled = newValue }
    }

    @_spi(LoomTools) public static var workingSpace: CGColorSpace? {
        get { LoomMetalGlass.workingSpace }
        set { LoomMetalGlass.workingSpace = newValue }
    }
}

final class LoomMetalGlass {
    static var enabled = ProcessInfo.processInfo.environment["TG_LOOM_METAL_GLASS"] == "1"
    static var reduceTransparency: () -> Bool = { LoomAccessibilityDisplay.reduceTransparency() }
    static var stills = false
    static var workingSpace: CGColorSpace?
    static var usable: Bool {
        guard enabled, !reduceTransparency() else { return false }
        if #available(macOS 10.14, *) { return LoomMetalGlassPipelines.shared != nil }
        return false
    }

    weak var layer: LoomLayer?
    var look = LoomMetalGlassLook()
    var path: CGPath?
    weak var group: LoomMetalGlassGroup?
    private(set) lazy var own = LoomMetalGlassGroup(spacing: -1)

    init(layer: LoomLayer) {
        self.layer = layer
    }
}

final class LoomMetalGlassGroup {
    let output = LoomMetalGlassLayer()
    weak var owner: CALayer?
    let spacing: CGFloat
    private(set) var members: [LoomMetalGlassWeak] = []
    var signature: Int?
    var dirty = true
    private var surfaces: [IOSurface] = []
    private var surfaceSpace = ""
    private var next = 0
    private(set) var draws = 0
    private(set) var lastCaptureSeconds = 0.0
    private(set) var lastGPUSeconds = 0.0
    private(set) var lastCopiedLayers = 0

    init(spacing: CGFloat) {
        self.spacing = spacing
        output.anchorPoint = .zero
        output.isGeometryFlipped = false
        output.contentsGravity = .resize
    }

    var current: [LoomMetalGlass] { members.compactMap { $0.glass } }

    func add(_ g: LoomMetalGlass) {
        members.removeAll { $0.glass == nil }
        if !members.contains(where: { $0.glass === g }) { members.append(LoomMetalGlassWeak(g)) }
        g.group = self
        dirty = true
    }

    func remove(_ g: LoomMetalGlass) {
        members.removeAll { $0.glass == nil || $0.glass === g }
        if g.group === self { g.group = nil }
        dirty = true
    }

    func mount(on owner: CALayer) {
        self.owner = owner
        if output.superlayer !== owner || owner.sublayers?.first !== output { owner.insertSublayer(output, at: 0) }
    }

    func unmount() {
        output.removeFromSuperlayer()
        output.contents = nil
        owner = nil
        surfaces = []
        signature = nil
        dirty = true
    }

    static func rootFrame(_ layer: CALayer, in root: CALayer, live: Bool) -> CGRect {
        if live, let p = layer.presentation(), let r = root.presentation() { return p.convert(p.bounds, to: r) }
        return layer.convert(layer.bounds, to: root)
    }

    struct Plan {
        var root: MetalGlassScene
        var scene: MetalGlassScene
        var pyramid: MetalGlassPyramidPlan
        var geometry: MetalGlassCapture
        var canvas: CGRect
        var originPixels: [Int]
        var rootPixels: [Int]
        var width: Int
        var height: Int
    }

    func plan(root: CALayer, scale: CGFloat, live: Bool, gamma: Double) -> Plan? {
        guard let owner else { return nil }
        let glasses = current.filter { $0.layer != nil && $0.layer?.isHidden == false }
        guard let first = glasses.first else { return nil }
        var frames: [(frame: [Double], cornerRadius: Double)] = []
        for g in glasses.prefix(MetalGlassUniforms.maxElements) {
            guard let l = g.layer else { continue }
            let f = LoomMetalGlassGroup.rootFrame(l, in: root, live: live)
            guard f.width >= 1, f.height >= 1 else { continue }
            let r = Double(max(0, min(g.look.radius, min(f.width, f.height) / 2)))
            frames.append(([Double(f.minX), Double(f.minY), Double(f.width), Double(f.height)], r))
        }
        let size = root.bounds.size
        guard !frames.isEmpty, owner.superlayer != nil, size.width >= 1, size.height >= 1 else { return nil }
        let smoothness = spacing >= 0 ? Double(spacing) : 8
        var scene = first.look.recipe(smoothness: smoothness).scene(canvas: [Double(size.width), Double(size.height)], scale: Double(scale), elements: frames)
        scene.renderOptions.targetGamma = gamma
        return LoomMetalGlassGroup.plan(scene, pad: 8)
    }

    static func plan(_ scene: MetalGlassScene, pad: Double) -> Plan? {
        let k = scene.scale
        let pyramid = MetalGlassPyramidPlan(scene: scene)
        let u = scene.unionFrame
        let m = scene.marginWidth + pad
        let x0 = Int(((u[0] - m) * k).rounded(.down)), y0 = Int(((u[1] - m) * k).rounded(.down))
        let x1 = Int(((u[0] + u[2] + m) * k).rounded(.up)), y1 = Int(((u[1] + u[3] + m) * k).rounded(.up))
        let width = x1 - x0, height = y1 - y0
        guard width > 0, height > 0, width <= 8192, height <= 8192, width * height <= 16_777_216 else { return nil }
        let ox = Double(x0) / k, oy = Double(y0) / k
        var geometry = pyramid.geometry
        geometry.originPoints = [geometry.originPoints[0] - ox, geometry.originPoints[1] - oy]
        let local = scene.offset(by: ox, oy, canvas: [Double(width) / k, Double(height) / k])
        return Plan(root: scene, scene: local, pyramid: pyramid, geometry: geometry,
                    canvas: CGRect(x: ox, y: oy, width: Double(width) / k, height: Double(height) / k),
                    originPixels: [x0, y0], rootPixels: [Int((scene.canvas[0] * k).rounded()), Int((scene.canvas[1] * k).rounded())],
                    width: width, height: height)
    }

    func hash(root: CALayer, plan: Plan, skipped: Set<ObjectIdentifier>, into h: inout Hasher) -> Bool {
        var active = false
        guard let owner else { return false }
        let limit = LoomLayerCopyLimit(stop: owner, skipped: skipped, clip: plan.canvas)
        var reached = false
        func visit(_ l: CALayer, _ clip: CGRect?) {
            for c in l.sublayers ?? [] {
                if reached { return }
                if c === owner {
                    reached = true
                    return
                }
                let check = limit.excludes(c, in: l, clip: clip)
                if check.skip { continue }
                h.combine(ObjectIdentifier(c))
                h.combine(c.position.x)
                h.combine(c.position.y)
                h.combine(c.bounds.width)
                h.combine(c.bounds.height)
                h.combine(c.bounds.minX)
                h.combine(c.bounds.minY)
                h.combine(c.opacity)
                h.combine(c.contents.map { ObjectIdentifier($0 as AnyObject) })
                h.combine(c.backgroundColor)
                if !CATransform3DIsIdentity(c.transform) { h.combine(NSValue(caTransform3D: c.transform)) }
                if let live = c as? LiveTextLayer { h.combine(live.version) }
                if let shape = c as? CAShapeLayer { h.combine(shape.path.map(ObjectIdentifier.init)); h.combine(shape.fillColor) }
                if c.animationKeys()?.isEmpty == false { active = true }
                visit(c, check.clip)
            }
        }
        visit(root, plan.canvas)
        h.combine(plan.scene)
        h.combine(plan.geometry)
        return active
    }

    @available(macOS 10.14, *)
    func draw(root: CALayer, scale: CGFloat, background: CGColor, space: LoomMetalGlassSpace, skipped: Set<ObjectIdentifier>, still: Bool) -> Bool {
        guard let pipelines = LoomMetalGlassPipelines.shared, let owner, let plan = plan(root: root, scale: scale, live: !still, gamma: space.gamma) else {
            output.contents = nil
            return false
        }
        var h = Hasher()
        let active = hash(root: root, plan: plan, skipped: skipped, into: &h)
        h.combine(space.name)
        let key = h.finalize()
        if !dirty, !active, signature == key, output.contents != nil, !still || !(output.contents is IOSurface) {
            place(plan, owner: owner, root: root, scale: scale, live: !still)
            return false
        }
        let start = CACurrentMediaTime()
        let limit = LoomLayerCopyLimit(stop: owner, skipped: skipped, clip: plan.canvas)
        guard let copy = LoomLayerCopy(root, presentation: !still, limit: limit),
              let backdrop = pipelines.capture(copy, origin: plan.canvas.origin, width: plan.width, height: plan.height, scale: scale,
                                               background: background, space: space.cgSpace) else { return false }
        lastCopiedLayers = limit.copied
        lastCaptureSeconds = CACurrentMediaTime() - start
        if surfaces.count < 2 || surfaces[0].width != plan.width || surfaces[0].height != plan.height || surfaceSpace != space.name {
            surfaces = (0..<2).compactMap { _ in LoomShaders.shared.makeStillTarget(width: plan.width, height: plan.height, space: space.cgSpace.copyPropertyList())?.0 }
            surfaceSpace = space.name
        }
        guard surfaces.count == 2, let target = pipelines.device.makeTexture(descriptor: LoomMetalGlassPipelines.surfaceDescriptor(plan.width, plan.height), iosurface: surfaces[next], plane: 0) else { return false }
        let gpu = CACurrentMediaTime()
        guard let composite = pipelines.render(plan, backdrop: backdrop, overlay: target, keepComposite: still) else { return false }
        lastGPUSeconds = CACurrentMediaTime() - gpu
        if still {
            let image = LoomShaders.readBack(composite)
            output.contents = space.name == LoomMetalGlassSpace.sRGB.name ? image : image?.copy(colorSpace: space.cgSpace)
        } else {
            output.contents = surfaces[next]
            next = 1 - next
        }
        signature = key
        dirty = false
        draws += 1
        place(plan, owner: owner, root: root, scale: scale, live: !still)
        return true
    }

    private func place(_ plan: Plan, owner: CALayer, root: CALayer, scale: CGFloat, live: Bool) {
        let frame: CGRect
        if live, let p = owner.presentation(), let r = root.presentation() {
            frame = p.convert(plan.canvas, from: r)
        } else {
            frame = owner.convert(plan.canvas, from: root)
        }
        if output.frame != frame { output.frame = frame }
        if output.contentsScale != scale { output.contentsScale = scale }
        if output.superlayer !== owner || owner.sublayers?.first !== output { owner.insertSublayer(output, at: 0) }
        let masked = current.count == 1 ? current.first?.path : nil
        if let path = masked, let l = current.first?.layer {
            let mask = output.mask as? LoomGlassOutlineMask ?? LoomGlassOutlineMask()
            let at = owner.convert(CGPoint.zero, from: l)
            var shift = CGAffineTransform(translationX: at.x - frame.minX, y: at.y - frame.minY)
            mask.frame = CGRect(origin: .zero, size: frame.size)
            mask.path = path.copy(using: &shift)
            if output.mask !== mask { output.mask = mask }
        } else if output.mask != nil {
            output.mask = nil
        }
    }
}

struct LoomMetalGlassSpace {
    let name: String
    let cgSpace: CGColorSpace
    let gamma: Double

    static let sRGB = LoomMetalGlassSpace(name: "sRGB", cgSpace: LoomRasterSpace.sRGB, gamma: 2.2)

    static func of(_ space: CGColorSpace?) -> LoomMetalGlassSpace {
        guard let space, space.model == .rgb else { return .sRGB }
        let name = (space.name as String?) ?? (space.copyICCData().map { "icc\(($0 as Data).hashValue)" } ?? "")
        if name.isEmpty || name == (CGColorSpace.sRGB as String) { return .sRGB }
        return LoomMetalGlassSpace(name: name, cgSpace: space, gamma: estimatedGamma(space) ?? 2.2)
    }

    static func estimatedGamma(_ space: CGColorSpace) -> Double? {
        guard space.copyICCData() != nil, let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return nil }
        func g(_ v: CGFloat) -> Double? {
            guard let c = CGColor(colorSpace: space, components: [v, v, v, 1])?.converted(to: linear, intent: .defaultIntent, options: nil),
                  let comps = c.components, comps.count >= 3, comps[1] > 0 else { return nil }
            return log(Double(comps[1])) / log(Double(v))
        }
        guard let a = g(0.25), let b = g(0.5), let c = g(0.75), abs(a - c) < 1e-3 else { return nil }
        return (b * 1000).rounded() / 1000
    }
}

struct LoomMetalGlassWeak {
    weak var glass: LoomMetalGlass?
    init(_ g: LoomMetalGlass) { glass = g }
}

final class LoomMetalGlassBoard {
    var groups: [ObjectIdentifier: LoomMetalGlassGroup] = [:]
    var scheduled = false
    var stopFrames: (() -> Void)?
    var observers: [NSObjectProtocol] = []
    private(set) var passes = 0
    private(set) var lastPassSeconds = 0.0
    private(set) var lastHashSeconds = 0.0

    var isEmpty: Bool { groups.isEmpty }

    func register(_ g: LoomMetalGlassGroup, owner: CALayer) {
        groups[ObjectIdentifier(owner)] = g
    }

    func drop(owner: CALayer) {
        groups[ObjectIdentifier(owner)] = nil
    }

    func record(pass seconds: Double) {
        passes += 1
        lastPassSeconds = seconds
    }

    func record(hash seconds: Double) {
        lastHashSeconds = seconds
    }
}

@available(macOS 10.14, *)
final class LoomMetalGlassPipelines {
    private static var made = false
    private static var instance: LoomMetalGlassPipelines?
    static var shared: LoomMetalGlassPipelines? {
        if made { return instance }
        made = true
        instance = LoomMetalGlassPipelines()
        return instance
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    let library: MTLLibrary
    let kernels: MTLLibrary
    let compiledAtRunTime: Bool
    private var pipelines: [String: MTLRenderPipelineState] = [:]
    private var computes: [String: MTLComputePipelineState] = [:]
    private var textures: [String: MTLTexture] = [:]
    private var renderer: CARenderer?
    private var rendererSpace: CGColorSpace?

    private init?() {
        guard let device = LoomShaders.shared.device, let queue = LoomShaders.shared.queue else { return nil }
        self.device = device
        self.queue = queue
        if let bundled = LoomShaders.builtinBundle().flatMap({ try? device.makeDefaultLibrary(bundle: $0) }),
           bundled.makeFunction(name: "glass_frag") != nil, bundled.makeFunction(name: "lg_capture") != nil {
            library = bundled
            kernels = bundled
            compiledAtRunTime = false
        } else {
            let options = MTLCompileOptions()
            options.fastMathEnabled = true
            guard let compiled = try? device.makeLibrary(source: LoomMetalGlassSource.program, options: options),
                  let pyramid = try? device.makeLibrary(source: LoomMetalGlassSource.pyramid, options: options) else { return nil }
            library = compiled
            kernels = pyramid
            compiledAtRunTime = true
        }
    }

    static func surfaceDescriptor(_ width: Int, _ height: Int) -> MTLTextureDescriptor {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.shaderRead, .renderTarget]
        return d
    }

    func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat, blend: Bool) -> MTLRenderPipelineState? {
        let key = "\(vertex)/\(fragment)/\(format.rawValue)/\(blend)"
        if let p = pipelines[key] { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: vertex)
        d.fragmentFunction = library.makeFunction(name: fragment)
        guard d.vertexFunction != nil, d.fragmentFunction != nil, let a = d.colorAttachments[0] else { return nil }
        a.pixelFormat = format
        if blend {
            a.isBlendingEnabled = true
            a.rgbBlendOperation = .add
            a.alphaBlendOperation = .add
            a.sourceRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one
            a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        guard let p = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        pipelines[key] = p
        return p
    }

    func compute(_ name: String) -> MTLComputePipelineState? {
        if let p = computes[name] { return p }
        guard let f = kernels.makeFunction(name: name), let p = try? device.makeComputePipelineState(function: f) else { return nil }
        computes[name] = p
        return p
    }

    func cached(_ role: String, _ w: Int, _ h: Int, _ format: MTLPixelFormat, mips: Int = 1, writable: Bool = false) -> MTLTexture? {
        let key = "\(role)/\(w)x\(h)/\(format.rawValue)/\(mips)/\(writable)"
        if let t = textures[key] { return t }
        if textures.count > 24 { textures.removeAll() }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: mips > 1)
        d.mipmapLevelCount = mips
        d.usage = writable ? [.shaderRead, .shaderWrite, .pixelFormatView] : [.shaderRead, .renderTarget, .pixelFormatView]
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        textures[key] = t
        return t
    }

    func purge() {
        textures.removeAll()
        renderer = nil
    }

    func capture(_ copy: LoomLayerCopy, origin: CGPoint, width: Int, height: Int, scale: CGFloat, background: CGColor, space: CGColorSpace) -> MTLTexture? {
        guard let texture = cached("backdrop", width, height, .bgra8Unorm), let clear = queue.makeCommandBuffer() else { return nil }
        let rgba = background.converted(to: space, intent: .defaultIntent, options: nil)?.components ?? [1, 1, 1, 1]
        let c = rgba.count >= 4 ? rgba : [rgba[0], rgba[0], rgba[0], rgba.count > 1 ? rgba[1] : 1]
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(Double(c[0] * c[3]), Double(c[1] * c[3]), Double(c[2] * c[3]), Double(c[3]))
        guard let encoder = clear.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.endEncoding()
        clear.commit()
        let r: CARenderer
        if let kept = renderer, rendererSpace === space {
            kept.setDestination(texture)
            r = kept
        } else {
            r = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue])
            renderer = r
            rendererSpace = space
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let canvas = LoomShaderSource()
        canvas.anchorPoint = .zero
        canvas.frame = CGRect(x: 0, y: 0, width: width, height: height)
        canvas.sublayerTransform = CATransform3DScale(CATransform3DMakeTranslation(0, CGFloat(height), 0), scale, -scale, 1)
        let holder = LoomShaderSource()
        holder.anchorPoint = .zero
        holder.frame = CGRect(x: 0, y: 0, width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        holder.bounds.origin = origin
        holder.isGeometryFlipped = true
        let root = copy.make()
        root.anchorPoint = .zero
        root.position = .zero
        root.transform = CATransform3DIdentity
        root.opacity = 1
        root.isHidden = false
        holder.addSublayer(root)
        canvas.addSublayer(holder)
        r.layer = canvas
        r.bounds = canvas.bounds
        CATransaction.commit()
        CATransaction.flush()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        r.addUpdate(r.bounds)
        r.render()
        r.endFrame()
        r.layer = nil
        CATransaction.flush()
        return texture
    }

    private func pass(_ cb: MTLCommandBuffer, target: MTLTexture, load: Bool) -> MTLRenderCommandEncoder? {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = load ? .load : .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        return cb.makeRenderCommandEncoder(descriptor: rp)
    }

    func render(_ plan: LoomMetalGlassGroup.Plan, backdrop: MTLTexture, overlay: MTLTexture?, keepComposite: Bool, into target: MTLTexture? = nil) -> MTLTexture? {
        let scene = plan.scene
        guard scene.renderOptions.drawGlass, !scene.elements.isEmpty, let cb = queue.makeCommandBuffer() else { return nil }
        let W = backdrop.width, H = backdrop.height
        guard let out = target ?? (keepComposite ? device.makeTexture(descriptor: LoomMetalGlassPipelines.surfaceDescriptor(W, H)) : cached("composite", W, H, .bgra8Unorm)),
              let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: backdrop, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: W, height: H, depth: 1),
                  to: out, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        guard let pyr = buildPyramid(plan, source: backdrop, commandBuffer: cb) else { return nil }
        let u = MetalGlassPacker.pack(scene: scene, capture: plan.geometry)
        guard let glass = pipeline("canvas_vert", "glass_frag", .bgra8Unorm, blend: true) else { return nil }
        for (target, load) in [(out, true), (overlay, false)] {
            guard let target else { continue }
            guard let enc = pass(cb, target: target, load: load) else { return nil }
            enc.setRenderPipelineState(glass)
            enc.setVertexBytes(u, length: u.count * 4, index: 1)
            enc.setFragmentBytes(u, length: u.count * 4, index: 1)
            enc.setFragmentTexture(pyr, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
        func layerPass(_ fragment: String, _ params: [Float]) -> Bool {
            guard let copy = cached("snapshot", W, H, .bgra8Unorm), let bl = cb.makeBlitCommandEncoder(),
                  let inPlace = pipeline("canvas_vert", fragment, .bgra8Unorm, blend: false),
                  let layered = pipeline("canvas_vert", fragment.replacingOccurrences(of: "_frag", with: "_overlay_frag"), .bgra8Unorm, blend: true) else { return false }
            bl.copy(from: out, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: W, height: H, depth: 1),
                    to: copy, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            bl.endEncoding()
            for (target, state) in [(out, inPlace), (overlay, layered)] {
                guard let target else { continue }
                guard let enc = pass(cb, target: target, load: true) else { return false }
                enc.setRenderPipelineState(state)
                enc.setVertexBytes(u, length: u.count * 4, index: 1)
                enc.setFragmentBytes(u, length: u.count * 4, index: 1)
                enc.setFragmentBytes(params, length: params.count * 4, index: 2)
                enc.setFragmentTexture(copy, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }
            return true
        }
        let gamma = scene.renderOptions.targetGamma
        if let t = scene.tint, !layerPass("tint_frag", MetalGlassTintPacker.pack(t, gamma: gamma)) { return nil }
        if let f = scene.contentFill, !layerPass("tint_frag", MetalGlassTintPacker.pack(f, gamma: gamma)) { return nil }
        if let f = scene.foreground {
            guard let copy = cached("snapshot", W, H, .bgra8Unorm), let bl = cb.makeBlitCommandEncoder(),
                  let lens = pipeline("canvas_vert", "foreground_frag", .bgra8Unorm, blend: true) else { return nil }
            bl.copy(from: out, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: W, height: H, depth: 1),
                    to: copy, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            bl.endEncoding()
            let params = MetalGlassForegroundPacker.pack(f, scale: scene.scale, width: W, height: H)
            for target in [out, overlay] {
                guard let target, let enc = pass(cb, target: target, load: true) else { continue }
                enc.setRenderPipelineState(lens)
                enc.setVertexBytes(u, length: u.count * 4, index: 1)
                enc.setFragmentBytes(u, length: u.count * 4, index: 1)
                enc.setFragmentBytes(params, length: params.count * 4, index: 2)
                enc.setFragmentTexture(copy, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }
        }
        if scene.renderOptions.drawRim, let rim = scene.rim, rim.opacity > 0, !layerPass("rim_frag", MetalGlassRimPacker.pack(rim, gamma: gamma)) { return nil }
        cb.commit()
        cb.waitUntilCompleted()
        return cb.error == nil ? out : nil
    }

    private func dispatch(_ enc: MTLComputeCommandEncoder, _ w: Int, _ h: Int) {
        let tw = 16, th = 16
        enc.dispatchThreadgroups(MTLSize(width: (w + tw - 1) / tw, height: (h + th - 1) / th, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
    }

    private func buildPyramid(_ glass: LoomMetalGlassGroup.Plan, source frame: MTLTexture, commandBuffer cb: MTLCommandBuffer) -> MTLTexture? {
        let plan = glass.pyramid
        let stored = plan.storedSize
        guard let cap = cached("capture", plan.capSize[0], plan.capSize[1], plan.captureHalf ? .rgba16Float : .rgba8Unorm, writable: true),
              let pyr = cached("pyramid8", stored[0], stored[1], .rgba8Unorm, mips: plan.mips, writable: true),
              let capture = compute("lg_capture"), let enc = cb.makeComputeCommandEncoder() else { return nil }
        let co = plan.capOriginCanvas
        let cp: [Float] = [Float(co[0]), Float(co[1]), Float(plan.capSize[0]), Float(plan.capSize[1]),
                           Float(plan.cpx), plan.downsampleCapture ? 1 : 0, Float(glass.rootPixels[0]), Float(glass.rootPixels[1]),
                           plan.yUp ? 1 : 0, Float(glass.originPixels[0]), Float(glass.originPixels[1])]
        enc.setComputePipelineState(capture)
        enc.setTexture(frame, index: 0)
        enc.setTexture(cap, index: 1)
        enc.setBytes(cp, length: cp.count * 4, index: 0)
        dispatch(enc, plan.capSize[0], plan.capSize[1])
        if plan.skipsPyramid {
            enc.endEncoding()
            return cap
        }
        let base = plan.texCoordBase
        let flip: Int32 = plan.yUp ? 1 : 0
        let hi = [plan.capSize[0] - 1, plan.capSize[1] - 1]
        let edgeMode = Int32(glass.scene.renderOptions.pyramidEdgeMode)
        var l1Level = 0
        func level(_ l: Int) -> MTLTexture? {
            pyr.makeTextureView(pixelFormat: .rgba8Unorm, textureType: .type2D, levels: l..<(l + 1), slices: 0..<1)
        }
        if !plan.noBaseMip {
            guard let copy = compute("lg_copy_base"), let l0 = level(0) else { enc.endEncoding(); return nil }
            let p: [Int32] = [Int32(base[0]), Int32(base[1]), Int32(hi[0]), Int32(hi[1]), Int32(stored[0]), Int32(stored[1]), edgeMode,
                              flip, Int32(plan.capSize[1])]
            enc.setComputePipelineState(copy)
            enc.setTexture(cap, index: 0)
            enc.setTexture(l0, index: 1)
            enc.setBytes(p, length: p.count * 4, index: 0)
            dispatch(enc, stored[0], stored[1])
            l1Level = 1
        }
        if l1Level < plan.mips {
            guard let blur = compute("lg_copy_blur"), let l1 = level(l1Level) else { enc.endEncoding(); return nil }
            let w = max(1, plan.dst0[0] >> 1), h = max(1, plan.dst0[1] >> 1)
            let p: [Int32] = [Int32(base[0]), Int32(base[1]), Int32(hi[0]), Int32(hi[1]), Int32(w), Int32(h), edgeMode,
                              flip, Int32(plan.capSize[1])]
            enc.setComputePipelineState(blur)
            enc.setTexture(cap, index: 0)
            enc.setTexture(l1, index: 1)
            enc.setBytes(p, length: p.count * 4, index: 0)
            dispatch(enc, w, h)
        }
        if l1Level + 1 < plan.mips {
            guard let down = compute("lg_downsample") else { enc.endEncoding(); return nil }
            enc.setComputePipelineState(down)
            for l in (l1Level + 1)..<plan.mips {
                guard let src = level(l - 1), let dst = level(l) else { enc.endEncoding(); return nil }
                let w = max(1, stored[0] >> l), h = max(1, stored[1] >> l)
                let p: [Float] = [Float(w), Float(h), 1 / Float(w), 1 / Float(h), plan.yUp ? 1 : 0]
                enc.setTexture(src, index: 0)
                enc.setTexture(dst, index: 1)
                enc.setBytes(p, length: p.count * 4, index: 0)
                dispatch(enc, w, h)
            }
        }
        enc.endEncoding()
        return pyr
    }
}

extension Renderer {
    static func metalGlassLook(_ v: Value, _ e: Element, theme: LoomTheme, keyWindow: Bool, pressed: Bool) -> LoomMetalGlassLook {
        var look = LoomMetalGlassLook()
        switch LoomSurfaceValues.field(v, "appearance")?.text {
        case "dark": look.dark = true
        case "light": look.dark = false
        case "chrome": look.dark = Renderer.lightness(theme.color(.token("background"), default: "background")) < 0.5
        default: look.dark = theme.isDark
        }
        look.clear = LoomSurfaceValues.field(v, "style")?.text == "clear"
        look.keyWindow = keyWindow
        look.interacting = pressed && LoomGlassTouch.isInteractive(e)
        if let t = LoomSurfaceValues.field(v, "tint"), t != .null {
            var tint = Renderer.glassTint(t, theme: theme)
            if let a = LoomSurfaceValues.field(v, "tintAlpha")?.asDouble { tint = tint.copy(alpha: CGFloat(a)) ?? tint }
            let srgb = tint.converted(to: LoomRasterSpace.sRGB, intent: .defaultIntent, options: nil) ?? tint
            let c = (srgb.components ?? []).map(Double.init)
            look.tint = c.count >= 4 ? Array(c.prefix(4)) : (c.count == 2 ? [c[0], c[0], c[0], c[1]] : nil)
        }
        look.radius = LoomSurfaceValues.number(v, "radius", "cornerRadius", default: e.style.cornerRadius > 0 ? e.style.cornerRadius : 16)
        return look
    }

    func metalGlassContainer(_ e: Element) -> (Element, LoomLayer)? {
        var p = e.parent
        while let x = p {
            if x.style.glassGroup >= 0 {
                guard let l = x.renderObject as? LoomLayer else { return nil }
                return (x, l)
            }
            p = x.parent
        }
        return nil
    }

    func applyMetalGlass(_ l: LoomLayer, _ e: Element, _ v: Value) {
        if let g = l.surface?.glass {
            recycleGlass(g)
            l.surface?.glass = nil
        }
        if let h = l.surface?.hostedGlass {
            recycleHostedGlass(h)
            l.surface?.hostedGlass = nil
        }
        let surface = l.surfaceIfNeeded()
        let glass = surface.metalGlass ?? LoomMetalGlass(layer: l)
        surface.metalGlass = glass
        glass.layer = l
        let key = LoomMetalGlass.stills ? true : (hostView?.window?.isKeyWindow ?? true)
        glass.look = Renderer.metalGlassLook(v, e, theme: theme, keyWindow: key, pressed: l.pressTransform != nil)
        glass.path = glassOutline(l, e)
        let target: LoomMetalGlassGroup
        let owner: CALayer
        if let (container, cl) = metalGlassContainer(e) {
            let cs = cl.surfaceIfNeeded()
            let spacing = max(0, container.style.glassGroup)
            if cs.metalGlassGroup == nil || cs.metalGlassGroup?.spacing != spacing {
                cs.metalGlassGroup?.unmount()
                cs.metalGlassGroup = LoomMetalGlassGroup(spacing: spacing)
            }
            target = cs.metalGlassGroup ?? glass.own
            owner = cl
            if glass.own.owner != nil {
                glass.own.unmount()
                metalGlass.drop(owner: l)
            }
        } else {
            target = glass.own
            owner = l
        }
        if let old = glass.group, old !== target { old.remove(glass) }
        target.add(glass)
        target.mount(on: owner)
        metalGlass.register(target, owner: owner)
        scheduleMetalGlass()
    }

    func recycleMetalGlass(_ glass: LoomMetalGlass, from l: LoomLayer) {
        if let g = glass.group {
            g.remove(glass)
            if g.current.isEmpty, let owner = g.owner {
                g.unmount()
                metalGlass.drop(owner: owner)
            } else {
                scheduleMetalGlass()
            }
        }
        if glass.own.owner != nil {
            glass.own.unmount()
            metalGlass.drop(owner: l)
        }
        l.surface?.metalGlass = nil
    }

    func recycleMetalGlassGroup(_ group: LoomMetalGlassGroup, from l: LoomLayer) {
        group.unmount()
        metalGlass.drop(owner: l)
        l.surface?.metalGlassGroup = nil
    }

    func scheduleMetalGlass() {
        guard !metalGlass.scheduled else { return }
        metalGlass.scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.metalGlass.scheduled = false
            self.drawMetalGlass(still: LoomMetalGlass.stills)
        }
        watchMetalGlass()
    }

    func markMetalGlassDirty() {
        guard !metalGlass.isEmpty else { return }
        scheduleMetalGlass()
    }

    private func watchMetalGlass() {
        if metalGlass.observers.isEmpty {
            let center = NotificationCenter.default
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                metalGlass.observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    guard let self, let w = note.object as? NSWindow, w === self.hostView?.window else { return }
                    self.refreshMetalGlassKeyState()
                })
            }
        }
        guard metalGlass.stopFrames == nil, !LoomMetalGlass.stills, let view = hostView as? LoomView else { return }
        metalGlass.stopFrames = view.loomFrames(maxFps: 60) { [weak self] _ in
            guard let self else { return }
            if self.metalGlass.isEmpty {
                self.metalGlass.stopFrames?()
                self.metalGlass.stopFrames = nil
                return
            }
            self.drawMetalGlass(still: false)
        }
    }

    private func refreshMetalGlassKeyState() {
        let key = hostView?.window?.isKeyWindow ?? true
        for g in metalGlass.groups.values {
            for m in g.current where m.look.keyWindow != key {
                m.look.keyWindow = key
                g.dirty = true
            }
        }
        scheduleMetalGlass()
    }

    @discardableResult
    func drawMetalGlass(still: Bool) -> Int {
        guard #available(macOS 10.14, *), !metalGlass.isEmpty else { return 0 }
        let start = CACurrentMediaTime()
        let background = theme.color(nil, default: "background")
        let space = LoomMetalGlassSpace.of(LoomMetalGlass.workingSpace ?? (still ? nil : hostView?.window?.colorSpace?.cgColorSpace))
        var skipped = Set<ObjectIdentifier>()
        if let view = hostView as? LoomView {
            func visit(_ e: Element) {
                if e.style.preventsCapture, let l = e.renderObject as? CALayer {
                    skipped.insert(ObjectIdentifier(l))
                    return
                }
                for c in e.children { visit(c) }
            }
            visit(view.runtime.root)
        }
        var order: [ObjectIdentifier: Int] = [:]
        var index = 0
        func number(_ l: CALayer) {
            order[ObjectIdentifier(l)] = index
            index += 1
            for c in l.sublayers ?? [] { number(c) }
        }
        if metalGlass.groups.count > 1 { number(root) }
        var drawn = 0
        let groups = metalGlass.groups.sorted { (order[$0.key] ?? Int.max) < (order[$1.key] ?? Int.max) }
        for (id, g) in groups {
            guard g.owner != nil, !g.current.isEmpty else {
                g.unmount()
                metalGlass.groups[id] = nil
                continue
            }
            if g.draw(root: root, scale: scale, background: background, space: space, skipped: skipped, still: still) { drawn += 1 }
        }
        if drawn > 0 { metalGlass.record(pass: CACurrentMediaTime() - start) } else { metalGlass.record(hash: CACurrentMediaTime() - start) }
        return drawn
    }
}
