import Foundation

public enum SpinnerDrawing {
    public struct Geometry {
        public let center: LoomPoint
        public let finStart: LoomPoint
        public let finEnd: LoomPoint
        public let lineWidth: CGFloat
    }

    public static let finCount = 12
    public static let stepInterval: TimeInterval = 0.04
    public static let stepAngle: CGFloat = 2 * .pi / CGFloat(finCount)
    public static let stoppedAlpha: CGFloat = 0.15

    public static func alpha(at position: Int, phase: Int) -> CGFloat {
        pow(0.85, CGFloat((position + phase) % finCount))
    }

    public static func geometry(for size: LoomSize) -> Geometry {
        let length = min(size.width, size.height)
        return Geometry(
            center: LoomPoint(x: size.width / 2, y: size.height / 2),
            finStart: LoomPoint(y: 0.234375 * length),
            finEnd: LoomPoint(y: 0.421875 * length),
            lineWidth: 0.0859375 * length)
    }
}
