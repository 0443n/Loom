import Foundation

public struct RadialProgressRingMotion {
    private static let progressDuration = 0.2
    private static let alphaDuration = 0.22
    private static let handoffDuration = 0.3

    public var targetProgress: CGFloat = 0
    public private(set) var displayedProgress: CGFloat = 0
    public private(set) var alpha: CGFloat = 0
    public private(set) var progressTrack: RadialProgressTrack?
    public private(set) var alphaTrack: RadialProgressTrack?

    public init() {}

    @inlinable public var isAnimating: Bool { progressTrack != nil || alphaTrack != nil }

    public mutating func setFetching(_ progress: CGFloat, force: Bool, entering: Bool, clockwise: Bool, animated: Bool, preserveFadeIn: Bool, at time: Double) {
        if force {
            displayedProgress = progress
        } else if entering && !animated {
            displayedProgress = 0
        }
        let difference = progress - displayedProgress
        if (clockwise && difference > 0) || (!clockwise && difference != 0) {
            progressTrack = RadialProgressTrack(from: displayedProgress, to: progress, start: time, delay: 0, duration: Self.progressDuration, curve: .linear)
        } else {
            progressTrack = nil
            displayedProgress = progress
        }
        targetProgress = progress
        if animated && alpha < 1 {
            alphaTrack = RadialProgressTrack(from: alpha, to: 1, start: time, delay: 0, duration: Self.alphaDuration, curve: .easeOut)
        } else if !(preserveFadeIn && (alphaTrack?.to ?? 0) >= 1) {
            alphaTrack = nil
            alpha = 1
        }
    }

    public mutating func setIdle(returningToRemote: Bool, animated: Bool, at time: Double) -> Bool {
        targetProgress = 0
        if animated && alpha > 0 {
            let progressDuration = returningToRemote ? Self.handoffDuration : Self.progressDuration
            let delay = returningToRemote ? 0.08 : Self.progressDuration * 0.6
            progressTrack = RadialProgressTrack(from: displayedProgress, to: returningToRemote ? 0 : 1, start: time, delay: 0, duration: progressDuration, curve: .easeOut)
            alphaTrack = RadialProgressTrack(from: alpha, to: 0, start: time, delay: delay, duration: Self.alphaDuration, curve: .easeInOut)
            return false
        }
        progressTrack = nil
        alphaTrack = nil
        displayedProgress = 0
        alpha = 0
        return true
    }

    public mutating func completeFlow(from progress: CGFloat, at time: Double) {
        alphaTrack = nil
        alpha = 1
        if abs(targetProgress - progress) > 0.001 {
            displayedProgress = progress
            progressTrack = RadialProgressTrack(from: progress, to: targetProgress, start: time, delay: 0, duration: Self.handoffDuration, curve: .easeOut)
        } else {
            progressTrack = nil
            displayedProgress = targetProgress
        }
    }

    public mutating func advance(to time: Double) -> Double? {
        if let progressTrack {
            displayedProgress = progressTrack.value(at: time)
            if progressTrack.isFinished(at: time) { self.progressTrack = nil }
        }
        if let alphaTrack {
            alpha = alphaTrack.value(at: time)
            if alphaTrack.isFinished(at: time) {
                self.alphaTrack = nil
                if alpha <= 0 {
                    displayedProgress = 0
                    progressTrack = nil
                    return alphaTrack.end
                }
            }
        }
        return nil
    }
}
