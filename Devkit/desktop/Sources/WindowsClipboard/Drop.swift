import Foundation

extension WindowsFormat {
    static func url(_ value: String) -> String? {
        guard value.utf16.count < Format.url.limit / 2,
              !value.contains(where: { $0.isWhitespace }),
              let url = URL(string: value, encodingInvalidCharacters: false),
              let scheme = url.scheme?.lowercased(), !url.isFileURL,
              !["http", "https"].contains(scheme) || url.host?.isEmpty == false else { return nil }
        return value
    }

    static func validPath(_ path: String) -> Bool {
        guard path.utf16.count < 32768, !path.utf8.contains(where: { $0 < 32 || $0 == 47 }) else { return false }
        if path.hasPrefix("\\\\") {
            let parts = path.dropFirst(2).split(separator: "\\", maxSplits: 2, omittingEmptySubsequences: false)
            return parts.count >= 2 && !parts[0].isEmpty && !parts[1].isEmpty && parts[0] != "." && parts[0] != "?"
        }
        let prefix = Array(path.utf8.prefix(3))
        return prefix.count == 3 && (65...90).contains(prefix[0] & 0xdf) && prefix[1] == 58 && prefix[2] == 92
    }

    static func drop(_ paths: [String]) -> [UInt8]? {
        guard (1...4096).contains(paths.count) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 20)
        bytes[0] = 20
        bytes[16] = 1
        for path in paths {
            guard validPath(path), let name = wide(path, limit: Format.files.limit - bytes.count - 2) else { return nil }
            bytes += name
        }
        return bytes + [0, 0]
    }

    static func paths(_ bytes: [UInt8]) -> [String]? {
        guard bytes.count >= 24, bytes.count.isMultiple(of: 2), bytes[16..<20].contains(where: { $0 != 0 }) else { return nil }
        var start = bytes.prefix(4).reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard start >= 20, start.isMultiple(of: 2), start < bytes.count else { return nil }
        var result: [String] = []
        for end in stride(from: start, to: bytes.count, by: 2) where bytes[end] == 0 && bytes[end + 1] == 0 {
            if start == end { return result.isEmpty ? nil : result }
            guard end - start < 65536, result.count < 4096,
                  let path = string(Array(bytes[start..<(end + 2)])), validPath(path) else { return nil }
            result.append(path)
            start = end + 2
        }
        return nil
    }
}

extension Clipboard {
    func copyURL(_ url: String) -> Bool {
        guard let valid = WindowsFormat.url(url),
              let bytes = WindowsFormat.wide(valid, limit: Format.url.limit) else { return false }
        return replace([.url: bytes, .text: bytes])
    }

    func copyPaths(_ paths: [String]) -> Bool {
        guard let bytes = WindowsFormat.drop(paths) else { return false }
        return replace([.files: bytes])
    }

    var paths: [String]? { read(.files).flatMap(WindowsFormat.paths) }

    var url: String? {
        snapshot { read in
            for kind: Format in [.url, .text] {
                if let bytes = read(kind), bytes.count <= Format.url.limit,
                   let string = WindowsFormat.string(bytes), let url = WindowsFormat.url(string) { return url }
            }
            return nil
        }
    }
}
