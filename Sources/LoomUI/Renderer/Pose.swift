import LoomCore
import LoomNavigation

public struct Pose: Equatable {
    public var x = 0.0
    public var y = 0.0
    public var opacity = 1.0

    public init(x: Double = 0.0, y: Double = 0.0, opacity: Double = 1.0) {
        (self.x, self.y, self.opacity) = (x, y, opacity)
    }

    public mutating func add(_ animation: ModalLayerAnimation, at elapsed: Double) {
        let progress = ModalLayerAnimation.curve(duration: animation.duration, springs: animation.springs).progress(at: elapsed)
        switch animation.change {
        case let .opacity(from, to): opacity *= Double(from).blended(Double(to), progress)
        case let .position(from, to): y += Double(from.y).blended(Double(to.y), progress)
        case .scaleX, .scaleY: break
        }
    }
}
