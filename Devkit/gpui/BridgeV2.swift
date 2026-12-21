#if DEBUG && os(macOS)
import Foundation

struct BridgeV2 {
    enum Opcode: UInt32 {
        case begin = 1, end, quad, linearGradient, image, path
        case pushClip, popClip, pushOpacity, popOpacity, pushTransform, popTransform
        case registerImage, releaseImage, registerPath, releasePath
        case radialGradient = 64, sweepGradient, beginMask, maskContent, endMask
    }

    private(set) var bytes = [UInt8]()

    mutating func word(_ value: UInt32) {
        bytes.append(UInt8(truncatingIfNeeded: value))
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
        bytes.append(UInt8(truncatingIfNeeded: value >> 16))
        bytes.append(UInt8(truncatingIfNeeded: value >> 24))
    }

    mutating func scalar(_ value: Float) { word(value.bitPattern) }

    mutating func wide(_ value: UInt64) {
        word(UInt32(truncatingIfNeeded: value))
        word(UInt32(value >> 32))
    }

    mutating func record(_ opcode: Opcode, payloadBytes: Int = 0) {
        word(opcode.rawValue)
        word(UInt32(8 + payloadBytes))
    }

    mutating func begin(sequence: UInt64, seconds: Double) {
        bytes.removeAll(keepingCapacity: true)
        record(.begin, payloadBytes: 24)
        word(2)
        word(0)
        wide(sequence)
        wide(seconds.bitPattern)
    }

    mutating func rect(_ rect: CGRect) {
        for value in [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height] { scalar(Float(value)) }
    }

    mutating func radii(_ tl: Float, _ tr: Float, _ br: Float, _ bl: Float) {
        scalar(tl)
        scalar(tr)
        scalar(br)
        scalar(bl)
    }

    mutating func resource(handle: UInt64, generation: UInt64) {
        wide(handle)
        wide(generation)
    }

    mutating func append(_ data: Data) { bytes.append(contentsOf: data) }

    mutating func end() -> Data {
        record(.end)
        return Data(bytes)
    }
}
#endif
