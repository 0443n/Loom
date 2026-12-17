import AppKit
import LoomCore

public final class LoomIconRaster {
    public struct Statistics: Equatable {
        public var hits: Int
        public var misses: Int
        public var bytes: Int
        public var count: Int
    }

    public static let shared = LoomIconRaster(byteLimit: 16 << 20, countLimit: 4096)

    private static let black = CGColor.loomSRGB(red: 0, green: 0, blue: 0, alpha: 1)

    private let lock = NSLock()
    private let cache: LoomImageCache<VectorRasterKey>
    private var hits = 0
    private var misses = 0

    public init(byteLimit: Int, countLimit: Int) {
        self.cache = LoomImageCache(byteLimit: byteLimit, countLimit: countLimit)
    }

    public func image(_ vector: LoomVector, size: CGSize? = nil, scale: CGFloat, tint: CGColor? = nil) -> CGImage? {
        let size = size ?? vector.size
        guard size.width > 0, size.height > 0, scale > 0, scale <= 8 else { return nil }
        let pw = Int((size.width * scale).rounded(.up)), ph = Int((size.height * scale).rounded(.up))
        guard pw > 0, ph > 0, pw <= 4096, ph <= 4096 else { return nil }
        let key = VectorRasterKey(digest: vector.digest, width: pw, height: ph, current: 0x0000_00ff, tint: tint.map(LoomVectorRender.rgba) ?? 1)
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache.get(key) {
            hits += 1
            return hit
        }
        misses += 1
        let image = LoomVectorRender.render(vector, VectorPrepared(vector.content), width: pw, height: ph, size: size, current: LoomIconRaster.black, tint: tint)
        cache.set(key, image)
        return image
    }

    public var statistics: Statistics {
        lock.lock()
        defer { lock.unlock() }
        return Statistics(hits: hits, misses: misses, bytes: cache.bytes, count: cache.count)
    }

    public func removeAll() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }
}

public final class LoomIconDrawing {
    public let vector: LoomVector
    private let prepared: VectorPrepared
    private static let black = CGColor.loomSRGB(red: 0, green: 0, blue: 0, alpha: 1)

    public init(_ vector: LoomVector) {
        self.vector = vector
        self.prepared = VectorPrepared(vector.content)
    }

    public func draw(in ctx: CGContext, rect: CGRect, flipped: Bool) {
        guard rect.width > 0, rect.height > 0 else { return }
        ctx.saveGState()
        if !flipped {
            ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
        }
        LoomVectorRender.draw(vector, prepared, in: ctx, rect: rect, current: LoomIconDrawing.black, tint: nil)
        ctx.restoreGState()
    }
}

public final class LoomIconImageRep: NSImageRep {
    public let drawing: LoomIconDrawing

    public init(_ drawing: LoomIconDrawing) {
        self.drawing = drawing
        super.init()
        size = drawing.vector.size
        hasAlpha = true
        isOpaque = false
        pixelsWide = NSImageRepMatchesDevice
        pixelsHigh = NSImageRepMatchesDevice
    }

    public required init?(coder: NSCoder) {
        return nil
    }

    public override func draw() -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        drawing.draw(in: ctx, rect: CGRect(origin: .zero, size: size), flipped: false)
        return true
    }

    public override func copy(with zone: NSZone? = nil) -> Any {
        let copy = LoomIconImageRep(drawing)
        copy.size = size
        return copy
    }
}

final class LoomIconImageState: @unchecked Sendable {
    let lock = NSRecursiveLock()
    var vector: LoomVector?
    var scaling: LoomVectorTable.Scaling = .vector
    var raster: LoomIconRaster?
    var rastered: Set<Int> = []
}

public final class LoomIconImage: NSImage, @unchecked Sendable {
    private let state = LoomIconImageState()

    public var vector: LoomVector? { state.vector }
    public var scaling: LoomVectorTable.Scaling { state.scaling }

    public static func make(_ vector: LoomVector, scaling: LoomVectorTable.Scaling, raster: LoomIconRaster = .shared) -> LoomIconImage? {
        guard vector.size.width > 0, vector.size.height > 0 else { return nil }
        let image = LoomIconImage(size: vector.size)
        image.state.vector = vector
        image.state.scaling = scaling
        image.state.raster = raster
        if scaling == .vector { image.addRepresentation(LoomIconImageRep(LoomIconDrawing(vector))) }
        return image
    }

    public var rasteredScales: [Int] {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.rastered.sorted()
    }

    public func prepare(scale: Int) {
        state.lock.lock()
        defer { state.lock.unlock() }
        guard scale == 1 || scale == 2, let vector = state.vector, let raster = state.raster, !state.rastered.contains(scale), let image = raster.image(vector, size: vector.size, scale: CGFloat(scale)) else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = vector.size
        addRepresentation(rep)
        state.rastered.insert(scale)
    }

    public override func bestRepresentation(for rect: NSRect, context: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> NSImageRep? {
        state.lock.lock()
        defer { state.lock.unlock() }
        if let density = LoomIconImage.density(rect: rect, size: size, context: context, hints: hints) {
            prepare(scale: density > 1 ? 2 : 1)
        } else {
            prepare(scale: 1)
            prepare(scale: 2)
        }
        return super.bestRepresentation(for: rect, context: context, hints: hints)
    }

    public override func copy(with zone: NSZone? = nil) -> Any {
        guard let vector = state.vector, let raster = state.raster, let copy = LoomIconImage.make(vector, scaling: state.scaling, raster: raster) else { return super.copy(with: zone) }
        copy.size = size
        for scale in rasteredScales { copy.prepare(scale: scale) }
        return copy
    }

    static func density(rect: NSRect, size: NSSize, context: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> CGFloat? {
        let device: CGFloat
        if let ctm = hints?[.ctm] as? AffineTransform {
            device = max(hypot(ctm.m11, ctm.m12), hypot(ctm.m21, ctm.m22))
        } else if let ctm = hints?[.ctm] as? NSAffineTransform {
            let t = ctm.transformStruct
            device = max(hypot(t.m11, t.m12), hypot(t.m21, t.m22))
        } else if let cg = context?.cgContext {
            let t = cg.userSpaceToDeviceSpaceTransform
            device = max(hypot(t.a, t.b), hypot(t.c, t.d))
        } else {
            return nil
        }
        let fit = size.width > 0 && size.height > 0 && rect.width > 0 && rect.height > 0 ? max(rect.width / size.width, rect.height / size.height) : 1
        return device * fit
    }
}

extension LoomIconRaster {
    public func nsImage(_ vector: LoomVector, scaling: LoomVectorTable.Scaling = .vector) -> NSImage? {
        LoomIconImage.make(vector, scaling: scaling, raster: self)
    }
}
