import AppKit

struct CallWindowTransitionOracle {
    struct Spring {
        let omega: Double
        let damping: Double

        static let position = Spring(omega: 21.0, damping: 0.84)
        static let width = Spring(omega: 22.5, damping: 0.74)
        static let height = Spring(omega: 19.0, damping: 0.76)
        static let openness = Spring(omega: 21.0, damping: 1.0)
        static let collapse = Spring(omega: 23.56, damping: 1.0)
        static let reveal = Spring(omega: 18.0, damping: 0.62)
        static let bounce = Spring(omega: 20.0, damping: 0.45)

        func remaining(at time: Double) -> CGFloat {
            if self.damping < 1 {
                let dampedOmega = self.omega * sqrt(1 - self.damping * self.damping)
                return CGFloat(exp(-self.damping * self.omega * time) * (cos(dampedOmega * time) + self.damping * self.omega / dampedOmega * sin(dampedOmega * time)))
            }
            return CGFloat((1 + self.omega * time) * exp(-self.omega * time))
        }

        func impulse(at time: Double) -> CGFloat {
            let dampedOmega = self.omega * sqrt(1 - self.damping * self.damping)
            let peak = atan(dampedOmega / (self.damping * self.omega)) / dampedOmega
            return CGFloat(exp(-self.damping * self.omega * (time - peak)) * sin(dampedOmega * time) / sin(dampedOmega * peak))
        }
    }

    struct Channel {
        let from: CGFloat
        let to: CGFloat
        let spring: Spring
        let tolerance: CGFloat

        func value(at time: Double) -> CGFloat {
            return self.to + (self.from - self.to) * self.spring.remaining(at: time)
        }

        var settlingTime: Double {
            let distance = abs(self.from - self.to)
            let step = 1 / 120.0
            var time = 2.0
            while time > 0, distance * abs(self.spring.remaining(at: time)) <= self.tolerance {
                time -= step
            }
            return min(2, max(0, time + step))
        }
    }

    struct Frame {
        var bubble: NSRect
        var radius: CGFloat
        var bubbleAlpha: CGFloat
        var shadowOpacity: CGFloat
        var content: NSRect
        var snapshot: NSRect
        var snapshotAlpha: CGFloat
    }

    var duration: Double = 0
    var frames: [Frame] = []
    var sourceDuration: Double = 0
    var sourceScales: [CGFloat] = []
    var sourceOpacities: [CGFloat] = []

    static func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    init(from start: NSRect, to end: NSRect, frameSize: NSSize, contentFrame: NSRect, cornerRadius: CGFloat, opening: Bool, sourceAlpha: Double = 1) {
        let springs: [Spring] = opening ? [.position, .position, .width, .height, .openness] : Array(repeating: .collapse, count: 5)
        let channels = [
            Channel(from: start.midX, to: end.midX, spring: springs[0], tolerance: 0.2),
            Channel(from: start.midY, to: end.midY, spring: springs[1], tolerance: 0.2),
            Channel(from: start.width, to: end.width, spring: springs[2], tolerance: 0.2),
            Channel(from: start.height, to: end.height, spring: springs[3], tolerance: 0.2),
            Channel(from: opening ? 0 : 1, to: opening ? 1 : 0, spring: springs[4], tolerance: 0.002)
        ]
        let duration = channels.map { $0.settlingTime }.max() ?? 0
        let count = max(2, Int(ceil(duration * 120)) + 1)
        let sourceSize = (opening ? start : end).size
        var sourceDelay: Double?
        self.duration = duration
        for index in 0 ..< count {
            let fraction = Double(index) / Double(count - 1)
            let values = index == count - 1 ? channels.map { $0.to } : channels.map { $0.value(at: fraction * duration) }
            let width = max(1, values[2])
            let height = max(1, values[3])
            let rect = NSMakeRect(values[0] - width / 2, values[1] - height / 2, width, height)
            let radius = min(cornerRadius, min(width, height) / 2)
            let openness = max(0, min(1, values[4]))
            let bubbleAlpha = opening ? Self.smoothstep(0, 0.2, openness) : Self.smoothstep(0, 0.35, openness)
            if sourceDelay == nil, opening ? openness >= 0.85 : openness <= 0.05 {
                sourceDelay = fraction * duration
            }
            let scale = max(width / frameSize.width, height / frameSize.height)
            let frameOrigin = NSMakePoint((width - frameSize.width * scale) / 2, (height - frameSize.height * scale) / 2)
            let content = NSMakeRect(rect.minX + frameOrigin.x + contentFrame.minX * scale, rect.minY + frameOrigin.y + contentFrame.minY * scale, contentFrame.width * scale, contentFrame.height * scale)
            let snapshotAlpha = 1 - Self.smoothstep(0.15, 0.7, openness)
            let snapshotScale = min(max(1, 72 / max(1, sourceSize.width, sourceSize.height)), width / max(1, sourceSize.width), height / max(1, sourceSize.height))
            let snapshotSize = NSMakeSize(sourceSize.width * snapshotScale, sourceSize.height * snapshotScale)
            frames.append(Frame(bubble: rect, radius: radius, bubbleAlpha: bubbleAlpha, shadowOpacity: 0.69 * openness * bubbleAlpha, content: content,
                                snapshot: NSMakeRect(rect.midX - snapshotSize.width / 2, rect.midY - snapshotSize.height / 2, snapshotSize.width, snapshotSize.height), snapshotAlpha: snapshotAlpha))
        }
        let delay = sourceDelay ?? duration
        let spring: Spring = opening ? .reveal : .bounce
        let total = delay + Channel(from: 0, to: 1, spring: spring, tolerance: 0.002).settlingTime
        let sourceCount = max(2, Int(ceil(total * 120)) + 1)
        sourceDuration = total
        for index in 0 ..< sourceCount {
            let fraction = Double(index) / Double(sourceCount - 1)
            let time = fraction * total - delay
            let scale: CGFloat
            if index == sourceCount - 1 {
                scale = 1
            } else if opening {
                scale = time < 0 ? 0.6 : 1 - 0.4 * spring.remaining(at: time)
            } else {
                scale = time < 0 ? 1 : 1 - 0.14 * spring.impulse(at: time)
            }
            sourceScales.append(scale)
            if opening {
                sourceOpacities.append(CGFloat(time < 0 ? 0 : sourceAlpha * Double(Self.smoothstep(0, 0.12, CGFloat(time)))))
            }
        }
    }
}
