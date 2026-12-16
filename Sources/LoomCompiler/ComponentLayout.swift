import Foundation
import LoomCore

public enum LoomComponentLayout {
    public static func replacement(_ source: String, for definition: String) throws -> String {
        var original = Lexer(definition)
        var replacement = Lexer(source)
        let base = try original.tokens()
        let proposed = try replacement.tokens()
        guard let end = base.firstIndex(where: { $0.kind == .symbol("{") }),
              end < proposed.count, zip(base[...end], proposed[...end]).allSatisfy({ $0.kind == $1.kind }) else {
            throw failure("Keep the original component signature")
        }
        var parser = Parser(proposed)
        let file = try parser.file()
        guard file.components.count == 1, let component = file.components.values.first,
              file.roots.isEmpty, file.imports.isEmpty, file.moduleImports.isEmpty, file.title.isEmpty,
              file.types.isEmpty, file.state.isEmpty, file.meta.isEmpty, file.shaders.isEmpty,
              file.handlers.isEmpty, file.functions.isEmpty, file.actionFunctions.isEmpty,
              file.gameAssets.isEmpty, file.voxels.isEmpty else { throw failure("Expected one layout component") }
        guard let start = definition.firstIndex(of: "{"), let finish = definition.lastIndex(of: "}"), start < finish else {
            throw failure("Invalid component definition")
        }
        let originalBody = String(definition[definition.index(after: start)..<finish])
        let body: String
        if component.name == "SectionGap", component.body.count == 1,
           case let .call("Spacer", args, nil, nil, modifiers, _) = component.body[0], args.isEmpty,
           modifiers.count == 1, let frame = modifiers.first, frame.name == "frame", frame.views == nil,
           frame.args.count == 1, let height = frame.args.first, height.label == "height" {
            body = "Spacer().frame(height: \(try measurement(height)))"
        } else {
            body = try wrap(component.body, original: originalBody, depth: 0)
        }
        return String(definition[...start]) + "\n" + body + "\n}"
    }

    private static func measurement(_ argument: Arg) throws -> Int {
        guard case let .expr(.literal(.int(value))) = argument.value, (0...60).contains(value) else {
            throw failure("Use a whole number from 0 to 60")
        }
        return value
    }

    private static func wrap(_ body: [ViewAST], original: String, depth: Int) throws -> String {
        guard body.count == 1, case let .call(name, args, children, nil, modifiers, _) = body[0] else {
            throw failure("Wrap exactly one BuiltIn() in layout containers")
        }
        if name == "BuiltIn", args.isEmpty, children == nil, modifiers.isEmpty { return original }
        guard depth < 4, let container = ["VStack", "HStack", "ZStack", "Group"].first(where: { $0 == name }),
              let children, args.count <= 1, modifiers.count <= 1 else {
            throw failure("Use up to four layout containers around BuiltIn()")
        }
        var layout = container
        if let spacing = args.first {
            guard ["VStack", "HStack"].contains(container), spacing.label == "spacing" else {
                throw failure("Only stack spacing can be specified")
            }
            layout += "(spacing: \(try measurement(spacing)))"
        }
        layout += " {\n" + (try wrap(children, original: original, depth: depth + 1)) + "\n}"
        if let modifier = modifiers.first {
            guard modifier.name == "padding", modifier.views == nil, (1...4).contains(modifier.args.count) else {
                throw failure("Only padding is supported on wrappers")
            }
            var labels = Set<String>()
            let padding = try modifier.args.map { argument -> String in
                if argument.label == nil, modifier.args.count == 1 { return String(try measurement(argument)) }
                guard let label = ["h", "v", "top", "bottom", "leading", "trailing"].first(where: { $0 == argument.label }),
                      labels.insert(label).inserted else { throw failure("Use a distinct padding edge") }
                return "\(label): \(try measurement(argument))"
            }
            layout += ".padding(" + padding.joined(separator: ", ") + ")"
        }
        return layout
    }

    private static func failure(_ message: String) -> CompileError {
        CompileError(message: message, line: 1, column: 1)
    }
}
