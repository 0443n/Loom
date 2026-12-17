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
