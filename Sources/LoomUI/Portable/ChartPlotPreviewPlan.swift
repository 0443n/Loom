import Foundation
import LoomCore
import LoomGeometry

struct ChartPlotOutlineStyle: Equatable {
    let lineWidth: CGFloat
    let sharpCorners: Bool
    let miterLimit: CGFloat

    init(step: Bool) {
        lineWidth = ChartSeriesPaint.lineWidth
        sharpCorners = step
        miterLimit = 10
    }
}

struct ChartPlotPreviewContextPlan: Equatable {
    let width: Int
    let height: Int
    let translateY: CGFloat
    let scaleX: CGFloat
    let scaleY: CGFloat
    let lineWidth: CGFloat
    let sharpJoin: Bool

    init?(size: CGSize, scale: CGFloat, type: ChartType) {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        guard pixels.width > 0, pixels.width <= 16_384, pixels.height > 0, pixels.height <= 16_384 else { return nil }
        width = Int(ceil(pixels.width))
        height = Int(ceil(pixels.height))
        translateY = pixels.height
        scaleX = scale
        scaleY = -scale
        lineWidth = ChartSeriesPaint.previewLineWidth(type)
        sharpJoin = type == .step
    }
}
