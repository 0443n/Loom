import Foundation

public final class LoomVectorTable {
    public struct FormatError: Error, CustomStringConvertible {
        public let description: String
    }

    public static let magic: [UInt8] = Array("LVT1".utf8)
    public static let maxEntries = 16_384
    public static let maxBytes = 64 << 20
    public static let maxNameBytes = 128

    private let bytes: [UInt8]
    private let ranges: [String: Range<Int>]
    private let limits: VectorLimits
    private let lock = NSLock()
    private var decoded: [String: LoomVector] = [:]
    private var rejected: Set<String> = []

    public var names: [String] { ranges.keys.sorted() }
    public var count: Int { ranges.count }

    public static func isValidName(_ name: String) -> Bool {
        let utf8 = Array(name.utf8)
        guard !utf8.isEmpty, utf8.count <= maxNameBytes else { return false }
        return utf8.allSatisfy { b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a) || b == 0x5f || b == 0x2d || b == 0x2e
        }
    }

    public static func encode(_ entries: [(name: String, vector: LoomVector)]) throws -> [UInt8] {
        guard entries.count <= maxEntries else { throw FormatError(description: "more than \(maxEntries) vectors") }
        var out = magic
        appendU32(&out, UInt32(entries.count))
        var seen = Set<String>()
        for entry in entries.sorted(by: { $0.name < $1.name }) {
            guard isValidName(entry.name) else { throw FormatError(description: "bad vector name \(entry.name)") }
            guard seen.insert(entry.name).inserted else { throw FormatError(description: "duplicate vector name \(entry.name)") }
            let name = Array(entry.name.utf8)
            let body = entry.vector.encoded()
            out.append(UInt8(name.count))
            out += name
            appendU32(&out, UInt32(body.count))
            out += body
            guard out.count <= maxBytes else { throw FormatError(description: "table is larger than \(maxBytes) bytes") }
        }
        return out
    }

    public init(bytes: [UInt8], limits: VectorLimits = .app) throws {
        guard bytes.count <= LoomVectorTable.maxBytes else { throw FormatError(description: "table is larger than \(LoomVectorTable.maxBytes) bytes") }
        guard bytes.count >= 8, Array(bytes[0..<4]) == LoomVectorTable.magic else { throw FormatError(description: "not a vector table") }
        let count = Int(LoomVectorTable.readU32(bytes, 4))
        guard count <= LoomVectorTable.maxEntries else { throw FormatError(description: "too many vectors") }
        var pos = 8
        var ranges: [String: Range<Int>] = [:]
        ranges.reserveCapacity(count)
        for _ in 0..<count {
            guard pos < bytes.count else { throw FormatError(description: "truncated name") }
            let nameLength = Int(bytes[pos])
            pos += 1
            guard nameLength > 0, pos + nameLength + 4 <= bytes.count else { throw FormatError(description: "truncated name") }
            guard let name = String(bytes: bytes[pos..<pos + nameLength], encoding: .utf8), LoomVectorTable.isValidName(name) else { throw FormatError(description: "bad vector name") }
            pos += nameLength
            let length = Int(LoomVectorTable.readU32(bytes, pos))
            pos += 4
            guard length > 0, length <= bytes.count - pos else { throw FormatError(description: "truncated vector \(name)") }
            guard ranges.updateValue(pos..<pos + length, forKey: name) == nil else { throw FormatError(description: "duplicate vector name \(name)") }
            pos += length
        }
        guard pos == bytes.count else { throw FormatError(description: "trailing bytes") }
        self.bytes = bytes
        self.ranges = ranges
        self.limits = limits
    }

    public func contains(_ name: String) -> Bool { ranges[name] != nil }

    public func vector(named name: String) -> LoomVector? {
        guard let range = ranges[name] else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let hit = decoded[name] { return hit }
        if rejected.contains(name) { return nil }
        guard let vector = try? LoomVector.decode(Array(bytes[range]), limits: limits) else {
            rejected.insert(name)
            return nil
        }
        decoded[name] = vector
        return vector
    }

    private static func appendU32(_ out: inout [UInt8], _ value: UInt32) {
        out += [UInt8(value & 0xff), UInt8((value >> 8) & 0xff), UInt8((value >> 16) & 0xff), UInt8(value >> 24)]
    }

    private static func readU32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
    }
}
