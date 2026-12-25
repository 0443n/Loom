import Foundation

public struct ChartSkeletonGradient {
    public static let duration = 1.35
    public static let start = ChartSkeletonGradient(phase: -0.5)
    public static let still = ChartSkeletonGradient(phase: 0.5)
    public static let end = ChartSkeletonGradient(phase: 1.5)
    private let phase: Double
    public var bends: [Double] { [phase - 0.5, phase, phase + 0.5] }

    public init(phase: Double) {
        self.phase = phase
    }

    public init(at time: Double) {
        let part = time.truncatingRemainder(dividingBy: Self.duration) / Self.duration
        self.init(phase: Self.start.phase + (Self.end.phase - Self.start.phase) * part)
    }

    public func stops(in rect: CGRect, width: CGFloat) -> [(position: Double, intensity: Double)] {
        let from = rect.minX / width
        let to = rect.maxX / width
        guard from.isFinite, to.isFinite, from < to else { return [] }

        func stop(_ location: CGFloat) -> (position: Double, intensity: Double) {
            let x = Double((location * width) / width)
            return (Double((location - from) / (to - from)), max(0, 1 - abs(x - phase) * 2))
        }

        var stops = [stop(from)]
        for bend in bends where bend > Double(from) && bend < Double(to) {
            stops.append(stop(CGFloat(bend)))
        }
        stops.append(stop(to))
        return stops
    }
}
