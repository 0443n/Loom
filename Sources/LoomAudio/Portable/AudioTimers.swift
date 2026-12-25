import Foundation

public protocol LoomAudioScheduling: AnyObject {
    func schedule(after seconds: Double, _ work: @escaping () -> Void) -> () -> Void
    func schedule(every seconds: Double, _ work: @escaping () -> Void) -> () -> Void
    func main(_ work: @escaping () -> Void)
}

public enum LoomAudioTimers {
    public static var shared: LoomAudioScheduling = LoomAudioDispatchTimers()
}

public final class LoomAudioDispatchTimers: LoomAudioScheduling {
    private let queue: DispatchQueue
    private let wake: () -> Void

    public init(queue: DispatchQueue = .main, wake: @escaping () -> Void = {}) { (self.queue, self.wake) = (queue, wake) }

    public func schedule(after seconds: Double, _ work: @escaping () -> Void) -> () -> Void {
        start(seconds, repeating: .infinity, work)
    }

    public func schedule(every seconds: Double, _ work: @escaping () -> Void) -> () -> Void {
        start(seconds, repeating: seconds, work)
    }

    public func main(_ work: @escaping () -> Void) {
        DispatchQueue.main.async(execute: work)
        wake()
    }

    private func start(_ delay: Double, repeating interval: Double, _ work: @escaping () -> Void) -> () -> Void {
        let timer = DispatchSource.makeTimerSource(queue: queue), hops = queue !== DispatchQueue.main
        var isCancelled = false
        timer.schedule(deadline: .now() + delay, repeating: interval, leeway: .milliseconds(interval >= 0.25 && interval.isFinite ? 50 : 0))
        timer.setEventHandler { [weak self] in
            guard hops else { return work() }
            self?.main { if !isCancelled { work() } }
        }
        timer.resume()
        return {
            isCancelled = true
            timer.cancel()
        }
    }
}
