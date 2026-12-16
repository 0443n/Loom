import Foundation
#if canImport(zlib)
import zlib
#endif

enum TiledCompression {
    static func inflate(_ input: Data, expected: Int) -> [UInt8]? {
        #if canImport(zlib)
        guard !input.isEmpty, expected > 0 else { return nil }
        var consumed = uLong(input.count)
        var written = uLongf(expected)
        var bytes = [UInt8](repeating: 0, count: expected)
        let status = uncompress2(&bytes, &written, Array(input), &consumed)
        guard status == Z_OK, consumed == input.count, written == expected else { return nil }
        return bytes
        #else
        return nil
        #endif
    }
}
