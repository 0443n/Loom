#if LOOM_CAPTURE
import CLoomHost
#endif

enum FrameStage: UInt32, CaseIterable {
    case idle, frame, handlers, layout, painter, shaping, elements, tiles, encode, acquire, submit, present, bench
}

@inline(__always) func timed<T>(_ stage: FrameStage, _ work: () throws -> T) rethrows -> T {
    #if LOOM_CAPTURE
    loom_host_stage(stage.rawValue)
    defer { loom_host_stage_end() }
    #endif
    return try work()
}
