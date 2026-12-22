import AppKit

final class MainLoop {
    static let shared = MainLoop()
    private var observers: [CFRunLoopObserver] = []
    private var sleptAt: CFTimeInterval?
    private var slept = 0.0

    func install() {
        guard observers.isEmpty else { return }
        observe(.beforeWaiting, order: CFIndex.max) { [weak self] in self?.sleptAt = CACurrentMediaTime() }
        observe(.afterWaiting, order: CFIndex.min) { [weak self] in
            guard let self, let start = self.sleptAt else { return }
            self.slept += CACurrentMediaTime() - start
            self.sleptAt = nil
        }
    }

    private func observe(_ activity: CFRunLoopActivity, order: CFIndex, _ action: @escaping () -> Void) {
        guard let observer = CFRunLoopObserverCreateWithHandler(nil, activity.rawValue, true, order, { _, _ in action() }) else { return }
        observers.append(observer)
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func run(until deadline: CFTimeInterval) -> Double {
        slept = 0
        sleptAt = nil
        let start = CACurrentMediaTime()
        autoreleasepool {
            for _ in 0..<8 where CFRunLoopRunInMode(.defaultMode, 0, true) == .handledSource {}
            while true {
                let left = deadline - CACurrentMediaTime()
                guard left > 0 else { break }
                CFRunLoopRunInMode(.defaultMode, left, true)
            }
        }
        return max(0, CACurrentMediaTime() - start - slept) * 1000
    }
}
