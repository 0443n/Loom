import Foundation

public struct ChartScales: Equatable {
    public let left: ChartVerticalScale
    public let right: ChartVerticalScale?
    public let currency: String
    public let rate: Double

    public init(data: ChartData, type: ChartType, options: ChartOptions, visible: [Bool], weights: [Double]? = nil,
                range: ClosedRange<Double>, plotHeight: CGFloat) {
        let window = ChartMath.verticalScaleWindow(x: data.x, range: range, leadingInterval: type.usesTrailingBuckets ? data.stepInterval : 0)
        let limits = ChartMath.visibleYRange(data: data, type: type, visible: visible, weights: weights, window: window, dualAxis: options.dualAxis)
        let single = ChartMath.verticalScale(range: limits.left, plotHeight: plotHeight, percent: type == .percent)
        if let limit = limits.right {
            let aligned = ChartMath.alignedVerticalScales(
                left: single,
                right: ChartMath.verticalScale(range: limit, plotHeight: plotHeight),
                leftVisible: visible.first ?? true,
                rightVisible: visible.dropFirst().first ?? true
            )
            left = aligned.left
            right = aligned.right
        } else {
            left = single
            right = nil
        }
        currency = options.currency
        rate = options.rate
    }

    public var leftTicks: [ChartYTick] {
        ChartMath.verticalTicks(scale: left, displayedRange: left.range, currency: currency)
    }

    public var rightTicks: [ChartYTick] {
        if !currency.isEmpty, rate > 0 {
            return ChartMath.verticalTicks(scale: left, displayedRange: left.range, currency: currency, rate: rate)
        }
        return right.map { ChartMath.verticalTicks(scale: $0, displayedRange: $0.range) } ?? []
    }
}
