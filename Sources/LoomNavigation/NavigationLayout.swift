import Foundation
import LoomCore
import LoomLayoutPlans

enum NavigationLayout {
    private static let lock = NSLock()
    private static var planner = LoomLayoutPlan(document: LoomPlans.navigation)
    private static var style = planner.evaluate("metrics", [])

    static func install(_ tokens: [String: Int]) {
        let plan = LoomLayoutPlan(document: LoomPlans.navigation, tokens: .record(tokens.mapValues(Value.int)))
        let metrics = plan.evaluate("metrics", [])
        lock.lock()
        planner = plan
        style = metrics
        lock.unlock()
    }

    static var metrics: LoomRecord {
        lock.lock()
        defer { lock.unlock() }
        return style
    }

    static func evaluate(_ name: String, _ arguments: [Value]) -> LoomRecord {
        lock.lock()
        defer { lock.unlock() }
        return planner.evaluate(name, arguments)
    }
}

public extension LoomNavigationStage {
    static func installLayoutTokens(_ tokens: [String: Int]) {
        NavigationLayout.install(tokens)
    }
}
