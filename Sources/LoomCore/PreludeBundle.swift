import Foundation

public struct LoomPreludeBundle: Equatable {
    public struct Family: Equatable {
        public var name: String
        public var text: String

        public init(name: String, text: String) {
            self.name = name
            self.text = text
        }
    }

    public static let marker = "//@family "

    public var core: String
    public var families: [Family]

    public init(core: String, families: [Family]) {
        self.core = core
        self.families = families
    }

    public init?(_ text: String) {
        let marker = Self.marker
        let separator = "\n" + marker
        var starts: [Range<String.Index>] = []
        if text.hasPrefix(marker) {
            starts.append(text.startIndex..<text.index(text.startIndex, offsetBy: marker.count))
        }
        var cursor = starts.last?.upperBound ?? text.startIndex
        while let found = text.range(of: separator, range: cursor..<text.endIndex) {
            starts.append(found)
            cursor = found.upperBound
        }
        guard let first = starts.first else { return nil }
        core = String(text[text.startIndex..<first.lowerBound])
        families = []
        for (index, start) in starts.enumerated() {
            let end = index + 1 < starts.count ? starts[index + 1].lowerBound : text.endIndex
            let rest = text[start.upperBound..<end]
            let newline = rest.firstIndex(of: "\n") ?? rest.endIndex
            let name = String(rest[rest.startIndex..<newline])
            let body = newline < rest.endIndex ? String(rest[rest.index(after: newline)...]) : ""
            families.append(Family(name: name, text: body))
        }
    }

    public var text: String {
        var out = core
        for family in families {
            out += "\n" + Self.marker + family.name + "\n" + family.text
        }
        return out
    }

    public func owners() -> [String: Int] {
        var owners: [String: Int] = [:]
        for (index, family) in families.enumerated() {
            for name in LoomPreludeNames.declared(in: family.text) { owners[name] = index }
        }
        return owners
    }

    public mutating func append(_ definition: String, toFamily index: Int?) {
        if let index, families.indices.contains(index) {
            families[index].text += "\n" + definition + "\n"
        } else {
            core += "\n" + definition + "\n"
        }
    }
}

public enum LoomPreludeNames {
    public static func declared(in text: String) -> [String] {
        let bytes = Array(text.utf8)
        var names: [String] = []
        var index = 0
        while index < bytes.count {
            if let keyword = keywordLength(bytes, at: index) {
                var start = index + keyword
                while start < bytes.count, bytes[start] == 0x20 { start += 1 }
                var end = start
                while end < bytes.count, isIdentifierPart(bytes[end]) { end += 1 }
                if end > start, isIdentifierStart(bytes[start]) {
                    names.append(String(decoding: bytes[start..<end], as: UTF8.self))
                }
            }
            while index < bytes.count, bytes[index] != 0x0A { index += 1 }
            index += 1
        }
        return names
    }

    public static func identifiers(in text: String) -> Set<String> {
        var words = Set<String>()
        forEachIdentifier(in: text) { words.insert($0) }
        return words
    }

    package static func forEachIdentifier(in text: String, _ body: (String) -> Void) {
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if isIdentifierStart(byte) {
                let start = index
                index += 1
                while index < bytes.count, isIdentifierPart(bytes[index]) { index += 1 }
                body(String(decoding: bytes[start..<index], as: UTF8.self))
            } else if isDigit(byte) {
                index += 1
                while index < bytes.count, isIdentifierPart(bytes[index]) { index += 1 }
            } else {
                index += 1
            }
        }
    }

    private static let keywords: [[UInt8]] = ["component ", "let ", "type ", "enum "].map { Array($0.utf8) }

    private static func keywordLength(_ bytes: [UInt8], at index: Int) -> Int? {
        for keyword in keywords where index + keyword.count <= bytes.count {
            if bytes[index..<(index + keyword.count)].elementsEqual(keyword) { return keyword.count }
        }
        return nil
    }

    private static func isIdentifierStart(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || byte == 0x5F
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= 0x30 && byte <= 0x39
    }

    private static func isIdentifierPart(_ byte: UInt8) -> Bool {
        isIdentifierStart(byte) || isDigit(byte)
    }
}

public struct LoomPreludeChanges {
    public let changed: Set<String>
    private let reaching: Set<String>

    public init(base: String, prelude: String) {
        let before = Self.definitions(in: base)
        let after = Self.definitions(in: prelude)
        var changed = Set<String>()
        for (name, body) in after where before[name] != body { changed.insert(name) }
        for name in before.keys where after[name] == nil { changed.insert(name) }
        self.changed = changed
        var callers: [String: [String]] = [:]
        for (name, body) in before {
            for word in LoomPreludeNames.identifiers(in: body) where word != name && before[word] != nil {
                callers[word, default: []].append(name)
            }
        }
        var reaching = changed
        var queue = Array(changed)
        while let next = queue.popLast() {
            for caller in callers[next] ?? [] where reaching.insert(caller).inserted {
                queue.append(caller)
            }
        }
        self.reaching = reaching
    }

    public var isEmpty: Bool { changed.isEmpty }

    public func affects(_ source: String) -> Bool {
        guard !reaching.isEmpty else { return false }
        var hit = false
        LoomPreludeNames.forEachIdentifier(in: source) { word in
            if !hit, reaching.contains(word) { hit = true }
        }
        return hit
    }

    static func definitions(in text: String) -> [String: String] {
        var definitions: [String: String] = [:]
        var name: String?
        var lines: [Substring] = []
        func close() {
            guard let name else { return }
            while let last = lines.last, last.allSatisfy({ $0 == " " || $0 == "\t" }) { lines.removeLast() }
            definitions[name] = lines.joined(separator: "\n")
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix(LoomPreludeBundle.marker) {
                close()
                name = nil
                lines = []
            } else if let declared = LoomPreludeNames.declared(in: String(line)).first {
                close()
                name = declared
                lines = [line]
            } else if name != nil {
                lines.append(line)
            }
        }
        close()
        return definitions
    }
}
