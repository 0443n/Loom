#if DEBUG || LOOM_TEST_CLOCK
import AppKit

@MainActor public final class LoomTestAnimationClock {
    private weak var view: LoomView?
    public let framesPerSecond: Int
    public private(set) var frame = 0
    public var time: TimeInterval { Double(frame) / Double(framesPerSecond) }

    public init?(view: LoomView, framesPerSecond: Int) {
        guard (1...240).contains(framesPerSecond), !view.committed else { return nil }
        self.view = view
        self.framesPerSecond = framesPerSecond
        let clock = view.frameClock ?? LoomFrameClock(view: view)
        guard !clock.manual else { return nil }
        view.frameClock = clock
        clock.useManualTime(period: 1 / Double(framesPerSecond))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.speed = 0
        view.layer?.timeOffset = 1
        CATransaction.commit()
        view.updateNow()
        CATransaction.flush()
    }

    public func advance() {
        guard let view, let clock = view.frameClock else { return }
        view.updateNow()
        CATransaction.flush()
        frame += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.timeOffset = 1 + time
        clock.advanceManual(to: 1 + time)
        CATransaction.commit()
        view.updateNow()
        CATransaction.flush()
    }
}
#endif
