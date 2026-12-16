#if DEBUG || LOOM_BENCH
import Darwin

enum DarwinCounters {
    private typealias SelfCounts = @convention(c) (Int32, UnsafeMutablePointer<UInt64>, Int) -> Int32
    private static let selfCounts: SelfCounts? = dlopen(nil, RTLD_NOW).flatMap { dlsym($0, "thread_selfcounts") }.map { unsafeBitCast($0, to: SelfCounts.self) }

    static func thread() -> (instructions: UInt64, cycles: UInt64)? {
        guard let selfCounts else { return nil }
        var words = [UInt64](repeating: 0, count: 2)
        guard selfCounts(1, &words, words.count * MemoryLayout<UInt64>.stride) == 0 else { return nil }
        return (words[0], words[1])
    }

    static func processInstructions() -> UInt64 {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? usage.ri_instructions : 0
    }
}
#endif
