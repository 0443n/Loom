import Foundation

@objc(LoomGPUIMetal)
final class MetalBridge: ValueTransformer {
    private static var angles = [Float]()
    private static var bytes = [UInt8]()
    private static let lock = NSLock()

    override func transformedValue(_ value: Any?) -> Any? {
        if let input = value as? [Any], let operation = input.first as? String {
            return BridgeV2.transform(operation, input)
        }
        guard let input = value as? [Double], (5...261).contains(input.count), input.count % 2 == 1,
              let side = UInt32(exactly: input[0]), (1...1024).contains(side),
              let top = UInt32(exactly: input[3]), let bottom = UInt32(exactly: input[4]) else { return nil }
        Self.lock.lock()
        defer { Self.bytes = []; Self.angles = []; Self.lock.unlock() }
        Self.angles = input.dropFirst(5).map(Float.init)
        Self.bytes = Array(repeating: 0, count: Int(side * side * 4))
        let ok = loom_gpui_v1(side, Float(input[1]), Float(input[2]), top, bottom, UInt32(Self.angles.count / 2), {
            MetalBridge.angles[Int($0)]
        }, { index, rgba in
            let i = Int(index) * 4
            MetalBridge.bytes[i] = UInt8(truncatingIfNeeded: rgba >> 24)
            MetalBridge.bytes[i + 1] = UInt8(truncatingIfNeeded: rgba >> 16)
            MetalBridge.bytes[i + 2] = UInt8(truncatingIfNeeded: rgba >> 8)
            MetalBridge.bytes[i + 3] = UInt8(truncatingIfNeeded: rgba)
        })
        return ok ? Data(Self.bytes) : nil
    }
}
