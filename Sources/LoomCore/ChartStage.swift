import Foundation
import LoomGeometry

public enum ChartStage {
    case error, skeleton, plot
}

extension ChartOptions {
    public var stage: ChartStage { !error.isEmpty ? .error : loading ? .skeleton : .plot }
}

public enum ChartErrorLayout {
    public static func maxWidth(in bounds: CGRect) -> CGFloat { bounds.width - 32 }

    public static func labelFrame(in bounds: CGRect, size: CGSize) -> CGRect {
        let width = min(maxWidth(in: bounds), size.width)
        return CGRect(x: floor((bounds.width - width) * 0.5), y: floor((bounds.height - size.height) * 0.5), width: width, height: size.height)
    }
}
