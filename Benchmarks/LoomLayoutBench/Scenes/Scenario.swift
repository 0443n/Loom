import Foundation
import LoomCompiler
import LoomCore

public protocol SceneStage: AnyObject {
    var data: SeededData { get set }

    func set(_ slot: String, _ value: Value, animation: Double)
    func apply(_ slot: String, _ operations: [LoomListOp], animation: Double)
    func count(_ slot: String) -> Int
    func wheel(_ dy: Double, dx: Double, phase: Int64, at point: CGPoint)
    func hover(at point: CGPoint)
    func press(at point: CGPoint)
    func drag(to point: CGPoint)
    func beginResize()
    func resize(to size: CGSize)
    func switchTheme(dark: Bool)
}

extension SceneStage {
    func set(_ slot: String, _ value: Value) { set(slot, value, animation: 0) }
    func apply(_ slot: String, _ operations: [LoomListOp]) { apply(slot, operations, animation: 0) }
    func wheel(_ dy: Double, phase: Int64, at point: CGPoint) { wheel(dy, dx: 0, phase: phase, at: point) }

    func fling(_ frame: Int, every cycle: Int = 60, speed: Double = 150, pattern: [Double] = [1, 1, -1, 1], horizontal: Bool = false, at point: CGPoint) {
        let step = frame % cycle
        guard step <= 10 else { return }
        let delta = pattern[frame / cycle % pattern.count] * speed * min(1, Double(step + 1) / 4)
        let phase: Int64 = step == 0 ? 1 : step == 10 ? 4 : 2
        let moved = step == 10 ? 0 : delta
        wheel(horizontal ? 0 : moved, dx: horizontal ? moved : 0, phase: phase, at: point)
    }
}

public struct MissingScenario: Error, CustomStringConvertible {
    public let description: String
}

public struct Scenario {
    public let name: String
    public let summary: String
    public let size: CGSize
    public let seed: UInt64
    public let state: (inout SeededData) -> [String: Value]
    public let step: (any SceneStage, Int) -> Void

    init(_ name: String, _ summary: String, size: CGSize = CGSize(width: 960, height: 1360), seed: UInt64,
         state: @escaping (inout SeededData) -> [String: Value], step: @escaping (any SceneStage, Int) -> Void) {
        self.name = name
        self.summary = summary
        self.size = size
        self.seed = seed
        self.state = state
        self.step = step
    }

    public static func named(_ name: String) throws -> Scenario {
        guard let scenario = all.first(where: { $0.name == name }) else { throw MissingScenario(description: "no scenario named \(name)") }
        return scenario
    }

    public func document() throws -> Document {
        guard let folder = Bundle.module.resourceURL?.appendingPathComponent("Scenarios") else { throw MissingScenario(description: "the scenario folder is missing") }
        func text(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }
        let file = folder.appendingPathComponent(name + ".loom")
        return try LoomCompiler.compile(try text(file), modules: { path, _ in
            let module = folder.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
            return LoomModuleSource(id: module.path, text: try text(module))
        }, sourceID: file.path)
    }

    public static var all: [Scenario] { chats + chatLists + searches + pickers + media + transitions + hard }
}
