import Foundation

public struct ChartPieLayout: Equatable {
    public struct Label: Equatable {
        public let center: CGPoint
        public let fontSize: CGFloat
    }

    public struct Sector: Equatable {
        public let center: CGPoint
        public let label: Label?
    }

    public let center: CGPoint
    public let radius: CGFloat
    public let sliceRadius: CGFloat

    public init(size: CGSize) {
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        radius = min(size.width, size.height) / 2
        sliceRadius = radius - radius / 15
    }

    public func sector(_ slice: ChartPieSlice, sliceCount: Int, pop: Double) -> Sector {
        let angle = (slice.startAngle + slice.endAngle) / 2, across = CGFloat(cos(angle)), down = CGFloat(sin(angle))
        let shift = sliceCount > 1 ? CGFloat(pop) * (radius - sliceRadius) : 0
        let tip = CGPoint(x: center.x + across * shift, y: center.y + down * shift)
        guard slice.fraction >= 0.015 else { return Sector(center: tip, label: nil) }
        let share = min(1, CGFloat(slice.fraction) * 8)
        let distance = sliceRadius * (1 - share / 2)
        return Sector(center: tip, label: Label(
            center: CGPoint(x: tip.x + across * distance, y: tip.y + down * distance),
            fontSize: max(1, (4 + (radius / 7 - 4) * share).rounded(.up))
        ))
    }
}
