struct LoomCostlyCall {
    static let leastSteps = 8_192
    static let cheapSteps = leastSteps / 4
    static let byteLimit = 256 << 10

    enum Argument: Hashable {
        case null
        case bool(Bool)
        case int(Int)
        case double(UInt64)

        init?(_ value: Value) {
            switch value {
            case .null: self = .null
            case let .bool(value): self = .bool(value)
            case let .int(value): self = .int(value)
            case let .double(value): self = .double(value.bitPattern)
            default: return nil
            }
        }
    }

    struct Key: Hashable {
        let function: Int32
        let arguments: [Argument]
        let steps: Int

        static func == (a: Key, b: Key) -> Bool { a.function == b.function && a.arguments == b.arguments }

        func hash(into hasher: inout Hasher) {
            hasher.combine(function)
            hasher.combine(arguments)
        }
    }

    struct Result {
        let text: String
        let steps: Int
    }

    private let function: Int32
    private let arguments: Expr

    init?(_ index: Int, _ exprs: [Expr]) {
        let code = exprs[index].code
        guard case let .apply(function, count)? = code.last, count > 0, exprs.indices.contains(Int(function)),
              exprs[Int(function)].deps.isEmpty, LoomCostlyCall.isPure(function, exprs, loops: true) else { return nil }
        for instruction in code.dropLast() {
            switch instruction {
            case let .jump(target), let .jumpIfFalse(target), let .shortCircuit(_, target):
                guard Int(target) < code.count else { return nil }
            case let .call(builtin, _):
                guard builtin.dependsOnlyOnArguments else { return nil }
            case let .apply(callee, _):
                guard LoomCostlyCall.isPure(callee, exprs, loops: false) else { return nil }
            case .host, .each, .frame, .store: return nil
            default: break
            }
        }
        self.function = function
        arguments = Expr(code: code.dropLast() + [.makeList(UInt16(count))])
    }

    private static func isPure(_ function: Int32, _ exprs: [Expr], loops: Bool) -> Bool {
        var seen: Set<Int> = [Int(function)]
        var pending = [Int(function)]
        while let index = pending.popLast() {
            guard exprs.indices.contains(index), loops || !exprs[index].iterates else { return false }
            for instruction in exprs[index].code {
                switch instruction {
                case .host: return false
                case let .call(builtin, _) where !builtin.dependsOnlyOnArguments: return false
                default: break
                }
            }
            for callee in exprs[index].callees() where seen.insert(callee.index).inserted { pending.append(callee.index) }
        }
        return true
    }

    func key(slots: [Value], locals: ValueBuffer, environment: LoomEnvironment?, exprs: [Expr], stack: inout VMValues) -> Key? {
        var steps = 0
        let value = VM.eval(arguments, slots: slots, locals: locals, env: environment, program: exprs, work: &steps, stack: &stack)
        guard case let .list(values) = value else { return nil }
        var known: [Argument] = []
        known.reserveCapacity(values.count)
        for value in values {
            guard let argument = Argument(value) else { return nil }
            known.append(argument)
        }
        return Key(function: function, arguments: known, steps: steps)
    }
}

struct LoomCostlyCalls {
    private(set) var calls: [Int: LoomCostlyCall]
    private var sites = SlotSet()

    init(_ calls: [Int: LoomCostlyCall]) {
        self.calls = calls
        for index in calls.keys { sites.insert(index) }
    }

    func contains(_ index: Int) -> Bool { sites.contains(index) }

    mutating func insert(_ call: LoomCostlyCall, at index: Int) {
        calls[index] = call
        sites.insert(index)
    }

    mutating func remove(_ index: Int) {
        guard calls[index] != nil else { return }
        calls[index] = nil
        self = LoomCostlyCalls(calls)
    }
}
