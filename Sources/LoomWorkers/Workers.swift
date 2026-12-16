import Foundation
import Loom2DAtomics
import Synchronization

package final class WorkerPool {
    package let maxWorkers = max(1, min(6, ProcessInfo.processInfo.activeProcessorCount / 2))
    private let name: String
    private let lock = NSLock()
    private var wake: [DispatchSemaphore] = []
    private var threads: [Thread] = []
    private var job: ((Int) -> Void)?
    private let exited = makeCounter()

    package init(name: String) {
        self.name = name
    }

    private func startIfNeeded() {
        guard threads.isEmpty, maxWorkers > 1 else { return }
        for i in 1..<maxWorkers {
            let semaphore = DispatchSemaphore(value: 0)
            wake.append(semaphore)
            let thread = Thread { [unowned self] in
                while true {
                    semaphore.wait()
                    self.job?(i)
                    _ = self.exited.increment()
                }
            }
            thread.name = "\(name) worker \(i)"
            thread.qualityOfService = .userInteractive
            thread.stackSize = 1 << 20
            threads.append(thread)
            thread.start()
        }
    }

    package func run(workers requested: Int, _ body: (Int) -> Void) {
        let workers = min(requested, maxWorkers)
        if workers <= 1 {
            body(0)
            return
        }
        lock.lock()
        defer { lock.unlock() }
        startIfNeeded()
        withoutActuallyEscaping(body) { b in
            job = b
            exited.reset()
            for i in 1..<workers { wake[i - 1].signal() }
            b(0)
            var spins = 0
            while exited.load() < Int32(workers - 1) {
                spins += 1
                if spins < 256 { l2d_pause() } else { sched_yield() }
            }
            job = nil
        }
    }
}

private protocol Counter: AnyObject {
    func increment() -> Int32
    func load() -> Int32
    func reset()
}

@available(macOS 15, *)
private final class AtomicCounter: Counter {
    private let word = Atomic<Int32>(0)

    func increment() -> Int32 { word.wrappingAdd(1, ordering: .acquiringAndReleasing).oldValue }
    func load() -> Int32 { word.load(ordering: .acquiring) }
    func reset() { word.store(0, ordering: .releasing) }
}

private final class LockedCounter: Counter {
    private let lock = NSLock()
    private var word: Int32 = 0

    func increment() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        let old = word
        word += 1
        return old
    }

    func load() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        return word
    }

    func reset() {
        lock.lock()
        word = 0
        lock.unlock()
    }
}

private func makeCounter() -> Counter {
    if #available(macOS 15, *) { return AtomicCounter() }
    return LockedCounter()
}

package final class StageSync {
    private var claims: [Counter] = []
    private var completions: [Counter] = []

    package init() {}

    package var bytes: Int {
        (claims.capacity + completions.capacity) * MemoryLayout<Counter>.stride + claims.count * 2 * MemoryLayout<Int32>.stride
    }

    package func prepare(_ stages: Int) -> StageSync {
        while claims.count < stages {
            claims.append(makeCounter())
            completions.append(makeCounter())
        }
        return self
    }

    package func reset(_ count: Int) {
        for i in 0..<count {
            claims[i].reset()
            completions[i].reset()
        }
    }

    package func claim(_ stage: Int) -> Int {
        Int(claims[stage].increment())
    }

    package func barrier(_ stage: Int, workers: Int) {
        let done = completions[stage]
        let target = Int32(workers)
        if done.increment() == target - 1 { return }
        var spins = 0
        while done.load() < target {
            spins += 1
            if spins < 256 { l2d_pause() } else { sched_yield() }
        }
    }
}

package struct StageRunner {
    @usableFromInline let sync: StageSync
    @usableFromInline let worker: Int
    @usableFromInline let workers: Int
    package var index = 0

    package init(sync: StageSync, worker: Int, workers: Int) {
        self.sync = sync
        self.worker = worker
        self.workers = workers
    }

    @inlinable @inline(__always) package mutating func parallel(_ n: Int, block: Int, _ work: (Int, Int) -> Void) {
        if workers == 1 {
            if n > 0 { work(0, n) }
            return
        }
        let s = index
        index += 1
        let blocks = (n + block - 1) / block
        while true {
            let b = sync.claim(s)
            if b >= blocks { break }
            work(b * block, min(n, (b + 1) * block))
        }
        sync.barrier(s, workers: workers)
    }

    @inlinable @inline(__always) package mutating func serial(_ work: () -> Void) {
        if workers == 1 {
            work()
            return
        }
        let s = index
        index += 1
        if worker == 0 { work() }
        sync.barrier(s, workers: workers)
    }
}
