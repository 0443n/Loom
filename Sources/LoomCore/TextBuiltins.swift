import Foundation

public enum LoomText {
    public static func isValidEmail(_ email: String) -> Bool {
        if let url = URL(string: email), url.host != nil || url.scheme != nil { return false }
        return email.range(of: #"[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,64}"#, options: .regularExpression) != nil
    }

    static func changeCase(_ fn: Builtin, _ value: Value) -> Value {
        fn == .lower ? lower(value) : upper(value)
    }

    static func lower(_ value: Value) -> Value {
        guard case let .string(text) = value else { return VM.string(value.text.lowercased()) }
        return keeps(text, from: 65) ? same(value, text) : VM.string(text.lowercased())
    }

    static func upper(_ value: Value) -> Value {
        guard case let .string(text) = value else { return VM.string(value.text.uppercased()) }
        return keeps(text, from: 97) ? same(value, text) : VM.string(text.uppercased())
    }

    @inline(__always)
    static func same(_ value: Value, _ text: String) -> Value {
        text.utf8.count <= VM.stringLimit ? value : .null
    }

    static func keeps(_ text: String, from: UInt8) -> Bool {
        if #available(macOS 26, *) { return keeps(text.utf8.span, from: from) }
        return keeps(text.utf8, from: from)
    }

    static func keeps(_ bytes: String.UTF8View, from: UInt8) -> Bool {
        for byte in bytes where byte >= 0x80 || byte &- from < 26 { return false }
        return true
    }

    @available(macOS 26, *)
    static func keeps(_ bytes: Span<UInt8>, from: UInt8) -> Bool {
        for i in bytes.indices {
            let byte = bytes[i]
            if byte >= 0x80 || byte &- from < 26 { return false }
        }
        return true
    }

    static func isPlain(_ text: String) -> Bool {
        if #available(macOS 26, *) { return isPlain(text.utf8.span) }
        return isPlain(text.utf8)
    }

    static func isPlain(_ bytes: String.UTF8View) -> Bool {
        for byte in bytes where byte >= 0x80 || byte == 13 { return false }
        return true
    }

    @available(macOS 26, *)
    static func isPlain(_ bytes: Span<UInt8>) -> Bool {
        var flags: UInt8 = 0
        for i in bytes.indices {
            let byte = bytes[i]
            flags |= byte | (byte == 13 ? 0x80 : 0)
        }
        return flags < 0x80
    }

    static func isASCII(_ text: String) -> Bool {
        if #available(macOS 26, *) { return isASCII(text.utf8.span) }
        return text.utf8.allSatisfy { $0 < 0x80 }
    }

    @available(macOS 26, *)
    static func isASCII(_ bytes: Span<UInt8>) -> Bool {
        for i in bytes.indices where bytes[i] >= 0x80 { return false }
        return true
    }

    static func identical(_ a: String, _ b: String) -> Bool {
        guard a.utf8.count == b.utf8.count else { return false }
        if #available(macOS 26, *) { return identical(a.utf8.span, b.utf8.span) }
        return a.utf8.elementsEqual(b.utf8)
    }

    @available(macOS 26, *)
    static func identical(_ x: Span<UInt8>, _ y: Span<UInt8>) -> Bool {
        guard x.count == y.count else { return false }
        for i in x.indices where x[i] != y[i] { return false }
        return true
    }

    static func contains(_ text: String, _ part: String) -> Bool {
        if part.isEmpty { return true }
        if #available(macOS 26, *) {
            #if compiler(>=6.3)
            let query = part.utf8Span
            let input = text.utf8Span
            let needle = query.span
            let bytes = input.span
            if query.isKnownASCII, input.isKnownASCII, needle[0] != 10, needle[needle.count - 1] != 13 {
                return search(bytes, needle)
            }
            #else
            let needle = part.utf8.span
            let bytes = text.utf8.span
            #endif
            if isPlain(needle), isPlain(bytes) { return search(bytes, needle) }
        } else if isPlain(part.utf8), isPlain(text.utf8) {
            return search(text.utf8, part.utf8)
        }
        return text.contains(part)
    }

    static func search(_ text: String, _ part: String) -> Bool {
        if #available(macOS 26, *) { return search(text.utf8.span, part.utf8.span) }
        return search(text.utf8, part.utf8)
    }

    @available(macOS 26, *)
    static func search(_ text: Span<UInt8>, _ part: Span<UInt8>) -> Bool {
        let length = part.count
        guard length <= text.count else { return false }
        guard length > 0 else { return true }
        let first = part[0]
        var i = 0
        let last = text.count - length
        while i <= last {
            if text[i] == first {
                var k = 1
                while k < length, text[i + k] == part[k] { k += 1 }
                if k == length { return true }
            }
            i += 1
        }
        return false
    }

    static func search(_ text: String.UTF8View, _ part: String.UTF8View) -> Bool {
        let length = part.count
        let total = text.count
        guard length <= total, let first = part.first else { return length == 0 }
        let rest = part.index(after: part.startIndex)
        var left = total - length
        var i = text.startIndex
        while true {
            if text[i] == first {
                var a = text.index(after: i)
                var b = rest
                while b != part.endIndex, text[a] == part[b] {
                    a = text.index(after: a)
                    b = part.index(after: b)
                }
                if b == part.endIndex { return true }
            }
            if left == 0 { return false }
            left -= 1
            i = text.index(after: i)
        }
    }

    @inline(__always)
    static func space(_ byte: UInt8) -> Bool { byte == 32 || (byte >= 9 && byte <= 13) }

    static func trim(_ value: Value) -> Value {
        guard case let .string(text) = value else { return VM.string(value.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let bytes = text.utf8
        guard let first = bytes.first, let last = bytes.last else { return value }
        if first > 32, first < 0x7F, last > 32, last < 0x7F { return same(value, text) }
        guard isASCII(text) else { return VM.string(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        var lo = bytes.startIndex
        var hi = bytes.endIndex
        while lo != hi, space(bytes[lo]) { lo = bytes.index(after: lo) }
        while hi != lo {
            let before = bytes.index(before: hi)
            guard space(bytes[before]) else { break }
            hi = before
        }
        if lo == bytes.startIndex, hi == bytes.endIndex { return same(value, text) }
        return VM.string(String(text[lo..<hi]))
    }
}
