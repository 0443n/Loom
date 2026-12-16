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
        if source.contains("BuiltIn()") {
            guard source.components(separatedBy: "BuiltIn").count == 2,
                  try wrapsOriginal(component.body),
                  let start = definition.firstIndex(of: "{"), let end = definition.lastIndex(of: "}"), start < end else {
                throw failure("Wrap exactly one BuiltIn() in layout containers")
            }
            return source.replacingOccurrences(of: "BuiltIn()", with: String(definition[definition.index(after: start)..<end]))
        }
        try validate(component.body)
        var originalParser = Parser(base)
        let originalFile = try originalParser.file()
        guard let originalComponent = originalFile.components[component.name],
              outlets(originalComponent.body) == outlets(component.body) else {
            throw failure("Preserve content and named slots")
        }
        return source
    }

    private static func wrapsOriginal(_ body: [ViewAST]) throws -> Bool {
        guard body.count == 1, case let .call(name, args, children, action, modifiers, _) = body[0],
              action == nil else { return false }
        if name == "BuiltIn" { return args.isEmpty && children == nil && modifiers.isEmpty }
        guard ["VStack", "HStack", "ZStack", "Group"].contains(name), let children else { return false }
        try validate(args)
        for modifier in modifiers {
            guard styles.contains(modifier.name), modifier.views == nil, modifier.name != "id" else { return false }
            try validate(modifier.args)
        }
        return try wrapsOriginal(children)
    }

    private static func failure(_ message: String) -> CompileError {
        CompileError(message: message, line: 1, column: 1)
    }

    private static func outlets(_ views: [ViewAST]) -> Set<String> {
        var result = Set<String>()
        for view in views {
            switch view {
            case .content: result.insert("content")
            case let .slot(name, arguments, children, _):
                result.insert("\(name)/\(arguments.count)")
                result.formUnion(outlets(children ?? []))
            case let .call(_, _, children, _, _, _): result.formUnion(outlets(children ?? []))
            case let .conditional(_, yes, no): result.formUnion(outlets(yes)); result.formUnion(outlets(no ?? []))
            case let .inlineFor(_, _, _, children, _), let .forEach(_, _, _, _, children, _, _): result.formUnion(outlets(children))
            case .local: break
            }
        }
        return result
    }

    private static let views: Set<String> = ["VStack", "HStack", "ZStack", "Spacer", "Text", "Image", "Rect", "Rectangle", "Circle", "Divider", "ScrollView", "List", "Group", "Button", "Grid", "Wrap"]
    private static let styles: Set<String> = ["frame", "padding", "margin", "background", "color", "cornerRadius", "border", "clip", "opacity", "lineLimit", "font", "fillWidth", "fillHeight", "alignSelf", "justify", "textAlign", "grow", "pixelCenter", "glass", "pressColor", "pressScale", "hoverColor", "tint", "id", "accessibility"]

    private static func validate(_ nodes: [ViewAST]) throws {
        for node in nodes {
            switch node {
            case .content: break
            case let .call(name, args, children, action, modifiers, _):
                guard views.contains(name), action == nil else { throw failure("Layout components cannot invoke \(name) or actions") }
                try validate(args)
                for modifier in modifiers {
                    guard styles.contains(modifier.name), modifier.views == nil else { throw failure("Unsupported layout modifier \(modifier.name)") }
                    try validate(modifier.args)
                }
                try validate(children ?? [])
            case let .slot(_, args, children, _):
                try args.forEach(validate)
                try validate(children ?? [])
            case let .conditional(condition, yes, no):
                try validate(condition)
                try validate(yes)
                try validate(no ?? [])
            case let .inlineFor(_, _, items, children, _):
                try validate(items)
                try validate(children)
            case let .forEach(_, _, items, key, children, modifiers, _):
                guard modifiers.isEmpty else { throw failure("Unexpected loop modifier") }
                try validate(items)
                if let key { try validate(key) }
                try validate(children)
            case let .local(_, value, _, _): try validate(value)
            }
        }
    }

    private static func validate(_ args: [Arg]) throws {
        for arg in args {
            guard case let .expr(expr) = arg.value else { throw failure("Layout actions are unavailable") }
            try validate(expr)
        }
    }

    private static func validate(_ expression: ExprAST) throws {
        switch expression {
        case .literal, .ident, .enumCase: break
        case let .field(value, _, _), let .unary(_, value): try validate(value)
        case let .binary(_, left, right), let .index(left, right): try validate(left); try validate(right)
        case let .ternary(condition, yes, no): try validate(condition); try validate(yes); try validate(no)
        case let .interpolation(values), let .list(values): try values.forEach(validate)
        case let .record(pairs): try pairs.forEach { try validate($0.1) }
        default: throw failure("Layout expressions cannot call functions or bind state")
        }
    }
}
