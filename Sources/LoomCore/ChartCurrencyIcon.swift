import Foundation

public struct ChartCurrencyIcon: Equatable {
    public enum Step: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, control: CGPoint)
        case close
    }

    public enum Paint: Equatable {
        case stroke(width: CGFloat)
        case fill(ChartTint)
    }

    public let outlines: [[Step]]
    public let paint: Paint

    public init?(currency: String) {
        switch currency {
        case "TON":
            outlines = [
                [
                    .move(CGPoint(x: 1, y: 0.8)),
                    .line(CGPoint(x: 7, y: 0.8)),
                    .curve(CGPoint(x: 7.6, y: 1.8), control: CGPoint(x: 7.8, y: 0.8)),
                    .line(CGPoint(x: 4.3, y: 7.4)),
                    .curve(CGPoint(x: 3.7, y: 7.4), control: CGPoint(x: 4, y: 7.9)),
                    .line(CGPoint(x: 0.4, y: 1.8)),
                    .curve(CGPoint(x: 1, y: 0.8), control: CGPoint(x: 0.2, y: 0.8)),
                    .close,
                ],
                [.move(CGPoint(x: 4, y: 1)), .line(CGPoint(x: 4, y: 7.3))],
            ]
            paint = .stroke(width: 1.1)
        case "XTR":
            let corners = (0..<10).map { index -> CGPoint in
                let radius: CGFloat = index % 2 == 0 ? 4 : 1.75
                let angle = -Double.pi * 0.5 + Double(index) * Double.pi / 5
                return CGPoint(x: 4.2 + CGFloat(cos(angle)) * radius, y: 4.2 + CGFloat(sin(angle)) * radius)
            }
            outlines = [[.move(corners[0])] + corners.dropFirst().map(Step.line) + [.close]]
            paint = .fill(ChartTint(0xFFAA00))
        default:
            return nil
        }
    }
}
