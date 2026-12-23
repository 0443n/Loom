import LoomCore
import QuartzCore

public extension LoomTiming {
    var function: CAMediaTimingFunction {
        switch self {
        case .named("linear"): return CAMediaTimingFunction(name: .linear)
        case .named("easeIn"): return CAMediaTimingFunction(name: .easeIn)
        case .named("easeOut"): return CAMediaTimingFunction(name: .easeOut)
        case .named("easeInOut"): return CAMediaTimingFunction(name: .easeInEaseOut)
        case .named: return CAMediaTimingFunction(name: .default)
        case let .bezier(a, b, c, d): return CAMediaTimingFunction(controlPoints: Float(a), Float(b), Float(c), Float(d))
        }
    }
}
