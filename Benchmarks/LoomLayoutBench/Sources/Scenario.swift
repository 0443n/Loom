import CoreGraphics
import LoomCore

public struct Scenario {
    public let name: String
    public let summary: String
    public let size: CGSize
    let seed: UInt64
    let state: (inout SeededData) -> [String: Value]
    let step: (Stage, Int) -> Void

    init(_ name: String, _ summary: String, size: CGSize = CGSize(width: 960, height: 1360), seed: UInt64,
         state: @escaping (inout SeededData) -> [String: Value], step: @escaping (Stage, Int) -> Void) {
        self.name = name
        self.summary = summary
        self.size = size
        self.seed = seed
        self.state = state
        self.step = step
    }

    public static func named(_ name: String) throws -> Scenario {
        guard let scenario = all.first(where: { $0.name == name }) else { throw LayoutBenchError.missingScenario(name) }
        return scenario
    }

    public static var all: [Scenario] { chats + chatLists + searches + pickers + media + transitions + hard }
}
