import Foundation

public final class LoomDocumentValue<Result> {
    private enum Phase {
        case idle
        case running
        case done(Result)
    }

    private let make: () -> Result
    private let condition = NSCondition()
    private var phase = Phase.idle

    public init(document: @escaping () -> Document?, handler: String, value name: String, trust: LoomTrust = .app, _ transform: @escaping (Value?) -> Result) {
        make = {
            guard let document = document() else { return transform(nil) }
            let runtime = LoomRuntime(document: document, trust: trust)
            runtime.handle(handler)
            return transform(runtime.value(of: name))
        }
    }

    public func prefetch() {
        condition.lock()
        guard case .idle = phase else {
            condition.unlock()
            return
        }
        phase = .running
        condition.unlock()
        loomDocumentValueQueue.async { self.land(self.make()) }
    }

    public var isReady: Bool {
        condition.lock()
        defer { condition.unlock() }
        if case .done = phase { return true }
        return false
    }

    public var value: Result {
        condition.lock()
        while true {
            switch phase {
            case let .done(result):
                condition.unlock()
                return result
            case .running:
                condition.wait()
            case .idle:
                phase = .running
                condition.unlock()
                let result = make()
                land(result)
                return result
            }
        }
    }

    private func land(_ result: Result) {
        condition.lock()
        phase = .done(result)
        condition.broadcast()
        condition.unlock()
    }
}

private let loomDocumentValueQueue = DispatchQueue(label: "loom.documentValue", qos: .userInitiated)
