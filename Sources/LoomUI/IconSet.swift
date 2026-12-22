import AppKit
import LoomCore

public final class LoomIconSet {
    public struct FormatError: Error, CustomStringConvertible {
        public let description: String
    }

    private static let counterLock = NSLock()
    private static var counter = 0

    public let identity: Int
    public let table: LoomVectorTable
    public let raster: LoomIconRaster
    private let lock = NSLock()
    private var images: [String: LoomImage] = [:]

    public init(table: LoomVectorTable) {
        LoomIconSet.counterLock.lock()
        LoomIconSet.counter += 1
        identity = LoomIconSet.counter
        LoomIconSet.counterLock.unlock()
        self.table = table
        raster = LoomIconRaster(byteLimit: 4 << 20, countLimit: 1024)
    }

    public convenience init(bytes: [UInt8]) throws {
        guard bytes.count <= LoomVectorTable.maxIconSetBytes else { throw FormatError(description: "icon set is larger than \(LoomVectorTable.maxIconSetBytes) bytes") }
        let table = try LoomVectorTable(bytes: bytes, limits: .skinIcon)
        guard table.count <= LoomVectorTable.maxIconSetEntries else { throw FormatError(description: "more than \(LoomVectorTable.maxIconSetEntries) icons") }
        self.init(table: table)
    }

    public var names: [String] { table.names }

    public func contains(_ name: String) -> Bool {
        table.contains(name)
    }

    public func vector(named name: String) -> LoomVector? {
        table.vector(named: name)
    }

    public func image(named name: String) -> LoomImage? {
        guard table.contains(name) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let hit = images[name] { return hit }
        guard let vector = table.vector(named: name), let image = LoomImage(vector: vector, raster: raster) else { return nil }
        images[name] = image
        return image
    }

    public var cachedImages: Int {
        lock.lock()
        defer { lock.unlock() }
        return images.count
    }
}
