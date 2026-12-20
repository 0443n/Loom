import CoreGraphics
import Foundation

public final class LoomBitmap {
    public static let bgra = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    static let ownedLimit = 32 << 10

    public static func rowBytes(_ width: Int, bytesPerPixel: Int = 4) -> Int {
        (width * bytesPerPixel + 63) & ~63
    }

    #if DEBUG
    private static let images = NSHashTable<CGImage>(options: [.weakMemory, .objectPointerPersonality])
    private static let liveLock = NSLock()
    static var live: Int {
        liveLock.lock()
        defer { liveLock.unlock() }
        return images.allObjects.count
    }
    #endif

    let context: CGContext
    let width: Int
    let height: Int
    let bytesPerRow: Int

    private struct Key: Hashable {
        let width, height, bits: Int
        let format: UInt32
        let space: ObjectIdentifier
    }

    private static let lock = NSLock()
    private final class Slot {
        let key: Key
        var context: CGContext?

        init(_ key: Key) { self.key = key }
    }

    private static var pool: [Key: Slot] = [:]
    private static var recent: Slot?
    private let slot: Slot?
    private var key: Key? { slot?.key }
    private var consumed = false

    static func draw(width: Int, height: Int, space: CGColorSpace, shareStride: Bool = false, _ paint: (CGContext) -> Void) -> CGImage? {
        let canvas: Int
        if shareStride, width > 0, width < ownedLimit / 4, height > 0, height <= (ownedLimit - 1) / rowBytes(width) {
            canvas = rowBytes(width) / 4
        } else {
            canvas = width
        }
        guard let bitmap = LoomBitmap(width: canvas, height: height, space: space) else { return nil }
        if bitmap.key != nil { bitmap.context.saveGState() }
        paint(bitmap.context)
        let image = bitmap.makeImage(width: width)
        bitmap.recycle()
        return image
    }

    init?(width: Int, height: Int, space: CGColorSpace, bitsPerComponent: Int = 8, bitmapInfo: UInt32 = LoomBitmap.bgra) {
        let bytesPerPixel = bitsPerComponent == 16 ? 8 : 4
        guard width > 0, height > 0, width <= Int(Int32.max) / bytesPerPixel else { return nil }
        let row = LoomBitmap.rowBytes(width, bytesPerPixel: bytesPerPixel)
        let (total, overflow) = row.multipliedReportingOverflow(by: height)
        guard !overflow, bitsPerComponent == 8 || bitsPerComponent == 16 else { return nil }
        var cached: CGContext?
        if total < LoomBitmap.ownedLimit {
            let key = Key(width: width, height: height, bits: bitsPerComponent, format: bitmapInfo, space: ObjectIdentifier(space))
            Self.lock.lock()
            let entry: Slot
            if let recent = Self.recent, recent.key == key {
                entry = recent
            } else if let other = Self.pool[key] {
                entry = other
                Self.recent = other
            } else {
                if Self.pool.count >= 64 { Self.pool.removeAll(keepingCapacity: true) }
                entry = Slot(key)
                Self.pool[key] = entry
                Self.recent = entry
            }
            cached = entry.context
            entry.context = nil
            Self.lock.unlock()
            slot = entry
        } else {
            slot = nil
        }
        guard let ctx = cached ?? CGContext(data: nil, width: width, height: height, bitsPerComponent: bitsPerComponent, bytesPerRow: row, space: space, bitmapInfo: bitmapInfo) else { return nil }
        self.context = ctx
        self.width = width
        self.height = height
        self.bytesPerRow = row
    }

    private func recycle() {
        guard let slot else { return }
        context.restoreGState()
        context.setAllowsAntialiasing(true)
        context.setAllowsFontSmoothing(true)
        context.setAllowsFontSubpixelPositioning(true)
        context.beginPath()
        context.textMatrix = .identity
        context.textPosition = .zero
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        Self.lock.lock()
        slot.context = context
        Self.lock.unlock()
    }

    func makeImage() -> CGImage? {
        makeImage(width: width)
    }

    private func makeImage(width: Int) -> CGImage? {
        guard let key else { return context.makeImage() }
        guard !consumed, let data = context.data, let space = context.colorSpace else { return nil }
        consumed = true
        guard context.bytesPerRow == bytesPerRow, context.height == height, context.bitsPerPixel == key.bits * 4 else { return nil }
        let snapshot = Data(bytes: data, count: bytesPerRow * height)
        return Self.image(snapshot, width: width, height: height, bytesPerRow: bytesPerRow, space: space, bits: key.bits, format: key.format)
    }

    public static func image(_ pixels: [UInt8], width: Int, height: Int, bytesPerRow: Int, space: CGColorSpace) -> CGImage? {
        guard width > 0, height > 0, bytesPerRow / 4 >= width, pixels.count / bytesPerRow >= height else { return nil }
        return image(Data(pixels.prefix(height * bytesPerRow)), width: width, height: height, bytesPerRow: bytesPerRow, space: space, bits: 8, format: bgra)
    }

    private static func image(_ snapshot: Data, width: Int, height: Int, bytesPerRow: Int, space: CGColorSpace, bits: Int, format: UInt32) -> CGImage? {
        guard let provider = CGDataProvider(data: snapshot as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: bits, bitsPerPixel: bits * 4,
                                  bytesPerRow: bytesPerRow, space: space, bitmapInfo: CGBitmapInfo(rawValue: format),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        #if DEBUG
        LoomBitmap.liveLock.lock()
        LoomBitmap.images.add(image)
        LoomBitmap.liveLock.unlock()
        #endif
        return image
    }
}
