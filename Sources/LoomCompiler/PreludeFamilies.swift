import Foundation
import LoomCore

public struct LoomPreludeComposition {
    private var plain: String
    private var bundle: LoomPreludeBundle?
    private let owners: [String: Int]

    public init(_ text: String) {
        bundle = LoomPreludeBundle(text)
        plain = bundle == nil ? text : ""
        owners = bundle?.owners() ?? [:]
    }

    public var text: String { bundle?.text ?? plain }

    public var isBundle: Bool { bundle != nil }

    public func appending(_ definition: String, declaring name: String) -> LoomPreludeComposition {
        var next = self
        if var bundle = next.bundle {
            bundle.append(definition, toFamily: owners[name])
            next.bundle = bundle
        } else {
            next.plain += "\n" + definition + "\n"
        }
        return next
    }
}

extension LoomCompiler {
    struct PreludeParts {
        var components: [String: ComponentAST]
        var constants: [(name: String, value: ExprAST, loc: Location)]
        var types: [String: TypeDeclaration]

        static func parse(_ source: String, ordinal: Int) throws -> PreludeParts {
            var lexer = Lexer(source, offsetBase: LoomCompiler.preludeBase + ordinal << 32)
            var parser = Parser(try lexer.tokens())
            let file = try parser.file(allowingComponentOverrides: true)
            return PreludeParts(components: file.components,
                                constants: file.state.filter { file.constantNames.contains($0.0) }.map { (name: $0.0, value: $0.1, loc: $0.2) },
                                types: file.types)
        }

        mutating func add(_ family: PreludeParts) {
            components.merge(family.components) { _, later in later }
            constants += family.constants
            types.merge(family.types) { _, later in later }
        }
    }

    static func preludeFile(offset: Int, families: [String]) -> String {
        let ordinal = (offset - preludeBase) >> 32
        guard ordinal > 0, ordinal <= families.count else { return "prelude" }
        return "prelude/" + families[ordinal - 1]
    }
}

final class PreludeSection {
    let name: String
    let ordinal: Int
    let text: String
    let declared: [String]
    private let lock = NSLock()
    private var parsed: Result<LoomCompiler.PreludeParts, Error>?
    private var words: Set<String>?

    init(name: String, ordinal: Int, text: String) {
        self.name = name
        self.ordinal = ordinal
        self.text = text
        declared = LoomPreludeNames.declared(in: text)
    }

    func parts() throws -> LoomCompiler.PreludeParts {
        lock.lock()
        defer { lock.unlock() }
        if let parsed { return try parsed.get() }
        let result = Result { try LoomCompiler.PreludeParts.parse(text, ordinal: ordinal) }
        parsed = result
        return try result.get()
    }

    var identifiers: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        if let words { return words }
        let found = LoomPreludeNames.identifiers(in: text)
        words = found
        return found
    }
}

final class PreludeSectionCache {
    static let shared = PreludeSectionCache()
    static let maximumBytes = 8 << 20
    static let maximumVariants = 3

    private let lock = NSLock()
    private var entries: [PreludeSection] = []
    private var bytes = 0

    func section(name: String, ordinal: Int, text: String) -> PreludeSection {
        lock.lock()
        defer { lock.unlock() }
        if let index = entries.lastIndex(where: { $0.ordinal == ordinal && $0.name == name && LoomCompiler.identicalSource($0.text, text) }) {
            let hit = entries.remove(at: index)
            entries.append(hit)
            return hit
        }
        let section = PreludeSection(name: name, ordinal: ordinal, text: text)
        let variants = entries.indices.filter { entries[$0].ordinal == ordinal && entries[$0].name == name }
        if variants.count >= Self.maximumVariants, let oldest = variants.first {
            bytes -= entries.remove(at: oldest).text.utf8.count
        }
        entries.append(section)
        bytes += text.utf8.count
        while bytes > Self.maximumBytes, entries.count > 1 {
            bytes -= entries.removeFirst().text.utf8.count
        }
        return section
    }
}

final class PreludeFamilyIndex {
    let families: [PreludeSection]
    let owner: [String: Int]
    let required: [Int]
    private let lock = NSLock()
    private var dependencies: [Int: [Int]] = [:]

    init(core: PreludeSection, families: [PreludeSection]) {
        self.families = families
        var owner: [String: Int] = [:]
        for (index, family) in families.enumerated() {
            for name in family.declared { owner[name] = index }
        }
        self.owner = owner
        required = Set(core.identifiers.compactMap { owner[$0] }).sorted()
    }

    var names: [String] { families.map(\.name) }

    func dependencies(of index: Int) -> [Int] {
        lock.lock()
        if let known = dependencies[index] {
            lock.unlock()
            return known
        }
        lock.unlock()
        let found = Set(families[index].identifiers.compactMap { owner[$0] }).subtracting([index]).sorted()
        lock.lock()
        dependencies[index] = found
        lock.unlock()
        return found
    }

    func collect(_ source: String, into indices: inout Set<Int>) {
        LoomPreludeNames.forEachIdentifier(in: source) { word in
            if let index = owner[word] { indices.insert(index) }
        }
    }

    func needed(referencing texts: [String], including appended: Set<Int> = []) -> [Int] {
        var needed = appended
        needed.formUnion(required)
        for text in texts { collect(text, into: &needed) }
        var queue = Array(needed)
        while let next = queue.popLast() {
            for dependency in dependencies(of: next) where needed.insert(dependency).inserted {
                queue.append(dependency)
            }
        }
        return needed.sorted()
    }
}
