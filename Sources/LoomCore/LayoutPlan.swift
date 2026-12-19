import Foundation

public final class LoomLayoutPlan {
    private let runtime: LoomRuntime

    public init(document: Document, tokens: Value = .null) {
        runtime = LoomRuntime(document: document, initialState: ["tokens": tokens], trust: .app)
    }

    public func evaluate(_ handler: String, _ arguments: [Value]) -> LoomRecord {
        guard runtime.handle(handler, arguments), case let .record(result) = runtime.value(of: "plan") else {
            preconditionFailure("Missing layout plan for \(handler)")
        }
        return result
    }
}

public extension LoomRecord {
    func layoutName(_ field: String) -> String {
        guard let name = self[field]?.asString, !name.isEmpty else {
            preconditionFailure("Missing layout name \(field)")
        }
        return name
    }

    func dimension(_ field: String) -> CGFloat {
        guard let value = self[field]?.asFiniteDouble else {
            preconditionFailure("Missing layout dimension \(field)")
        }
        return CGFloat(value)
    }

    func frame(_ field: String) -> CGRect {
        guard let values = self[field]?.asList, values.count == 4,
              let x = values[0].asFiniteDouble, let y = values[1].asFiniteDouble,
              let width = values[2].asFiniteDouble, let height = values[3].asFiniteDouble else {
            preconditionFailure("Invalid layout frame \(field)")
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
