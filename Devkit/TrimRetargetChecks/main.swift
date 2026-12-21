#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct CaseResult {
    let name: String
    var failures: [String] = []

    mutating func check(_ condition: Bool, _ message: String) {
        if !condition { failures.append(message) }
    }

    mutating func expect(_ actual: TrimEndpoints?, _ expected: TrimEndpoints, _ label: String) {
        guard let actual else {
            failures.append("\(label): expected \(expected), got nil")
            return
        }
        let close = abs(actual.start - expected.start) <= 1e-12 && abs(actual.end - expected.end) <= 1e-12
        check(close, "\(label): expected \(expected), got \(actual)")
    }
}

final class Recorder {
    var startArguments: [Double] = []
    var endArguments: [Double] = []

    func outgoing(beginTime: Double, duration: Double, start: @escaping (Double) -> Double, end: @escaping (Double) -> Double) -> TrimRetarget.Outgoing {
        TrimRetarget.Outgoing(
            beginTime: beginTime,
            duration: duration,
            sampleStart: { time in
                self.startArguments.append(time)
                return start(time)
            },
            sampleEnd: { time in
                self.endArguments.append(time)
                return end(time)
            }
        )
    }

    func reset() {
        startArguments = []
        endArguments = []
    }
}

func loadingStart(_ time: Double) -> Double { 0.1 * (time - 10) }
func loadingEnd(_ time: Double) -> Double { 0.3 + 0.2 * (time - 10) }

func checkPairedTime() -> CaseResult {
    var result = CaseResult(name: "pairedTime")
    let recorder = Recorder()
    guard var retarget = TrimRetarget(model: TrimEndpoints(start: 0.2, end: 0.7)) else {
        result.check(false, "valid model rejected")
        return result
    }
    let loading = recorder.outgoing(beginTime: 10, duration: 2, start: loadingStart, end: loadingEnd)
    let pair = retarget.retarget(to: TrimEndpoints(start: 0, end: 0.8), at: 11, outgoing: loading)

    result.check(recorder.startArguments == [11], "start sampler arguments \(recorder.startArguments)")
    result.check(recorder.endArguments == [11], "end sampler arguments \(recorder.endArguments)")
    result.check(recorder.startArguments == recorder.endArguments, "endpoints sampled on different ticks")
    result.expect(pair?.from, TrimEndpoints(start: 0.1, end: 0.5), "halfway presentation")
    result.expect(pair?.model, TrimEndpoints(start: 0, end: 0.8), "model endpoints")
    result.check(pair?.presentationTime == 11, "presentation time \(String(describing: pair?.presentationTime))")
    result.check(pair?.generation == 1, "first generation")
    result.check(pair.map(retarget.isCurrent) == true, "fresh pair is current")
    result.check(abs(loadingEnd(11 + 1.0 / 60) - 0.5) > 1e-3, "a neighbouring tick would jump")

    let generation = retarget.generation
    recorder.reset()
    result.check(retarget.retarget(to: TrimEndpoints(start: 0, end: 1), at: .nan, outgoing: loading) == nil, "NaN timestamp accepted")
    let broken = recorder.outgoing(beginTime: 10, duration: 2, start: { _ in .nan }, end: loadingEnd)
    result.check(retarget.retarget(to: TrimEndpoints(start: 0, end: 1), at: 11, outgoing: broken) == nil, "NaN sample accepted")
    let reversed = recorder.outgoing(beginTime: 10, duration: -1, start: loadingStart, end: loadingEnd)
    result.check(retarget.retarget(to: TrimEndpoints(start: 0, end: 1), at: 11, outgoing: reversed) == nil, "negative duration accepted")
    result.check(retarget.generation == generation, "rejected retarget advanced the generation")
    result.check(TrimRetarget(model: TrimEndpoints(start: .infinity, end: 1)) == nil, "infinite model accepted")
    return result
}

func checkPrestart() -> CaseResult {
    var result = CaseResult(name: "prestart")
    let recorder = Recorder()
    guard var retarget = TrimRetarget(model: TrimEndpoints(start: 0, end: 0.3)) else {
        result.check(false, "valid model rejected")
        return result
    }
    let loading = recorder.outgoing(beginTime: 10, duration: 2, start: loadingStart, end: loadingEnd)
    let early = retarget.retarget(to: TrimEndpoints(start: 0, end: 0.6), at: 9, outgoing: loading)
    result.check(recorder.startArguments == [10] && recorder.endArguments == [10], "before the first frame both samplers read the begin time: \(recorder.startArguments) \(recorder.endArguments)")
    result.expect(early?.from, TrimEndpoints(start: 0, end: 0.3), "pre-start presentation")

    guard let early else { return result }
    recorder.reset()
    let pending = recorder.outgoing(
        beginTime: 12,
        duration: 1,
        start: { time in early.from.start + (early.model.start - early.from.start) * (time - 12) },
        end: { time in early.from.end + (early.model.end - early.from.end) * (time - 12) }
    )
    let replacement = retarget.retarget(to: TrimEndpoints(start: 0.1, end: 0.9), at: 11.5, outgoing: pending)
    result.check(recorder.startArguments == [12] && recorder.endArguments == [12], "pre-start replacement samples at its begin time")
    result.expect(replacement?.from, early.from, "replacement continues from the unstarted animation")
    result.check(replacement?.generation == 2, "replacement advances the generation")
    result.check(!retarget.isCurrent(early), "replaced pair is stale")
    result.check(replacement.map(retarget.isCurrent) == true, "replacement is current")
    return result
}

func checkFinished() -> CaseResult {
    var result = CaseResult(name: "finished")
    let recorder = Recorder()
    guard var retarget = TrimRetarget(model: TrimEndpoints(start: 0.2, end: 0.7)) else {
        result.check(false, "valid model rejected")
        return result
    }
    let loading = recorder.outgoing(beginTime: 10, duration: 2, start: loadingStart, end: loadingEnd)
    let late = retarget.retarget(to: TrimEndpoints(start: 0, end: 1), at: 20, outgoing: loading)
    result.check(recorder.startArguments == [12] && recorder.endArguments == [12], "after completion both samplers read the end time")
    result.expect(late?.from, TrimEndpoints(start: 0.2, end: 0.7), "completed presentation")

    let exact = retarget.retarget(to: TrimEndpoints(start: 0.1, end: 0.4), at: 12, outgoing: recorder.outgoing(beginTime: 10, duration: 2, start: loadingStart, end: loadingEnd))
    result.expect(exact?.from, TrimEndpoints(start: 0.2, end: 0.7), "exact completion")

    let settled = retarget.retarget(to: TrimEndpoints(start: 0, end: 0.5), at: 30, outgoing: nil)
    result.expect(settled?.from, TrimEndpoints(start: 0.1, end: 0.4), "settled ring starts from its model")
    result.check(settled?.presentationTime == nil, "settled ring reports a sample time")
    result.check(settled?.generation == 3, "generations count every retarget")
    return result
}

func checkRecycled() -> CaseResult {
    var result = CaseResult(name: "recycled")
    let recorder = Recorder()
    guard var retarget = TrimRetarget(model: TrimEndpoints(start: 0, end: 0.3)) else {
        result.check(false, "valid model rejected")
        return result
    }
    let loading = recorder.outgoing(beginTime: 10, duration: 2, start: loadingStart, end: loadingEnd)
    guard let beforeRecycle = retarget.retarget(to: TrimEndpoints(start: 0, end: 0.8), at: 11, outgoing: loading) else {
        result.check(false, "retarget before recycling failed")
        return result
    }

    result.check(retarget.recycle(to: TrimEndpoints(start: 0, end: 0)), "recycle rejected")
    result.check(!retarget.isCurrent(beforeRecycle), "pair from before recycling is still current")
    result.check(retarget.model == TrimEndpoints(start: 0, end: 0), "recycled model")
    result.check(!retarget.recycle(to: TrimEndpoints(start: .nan, end: 0)), "NaN recycle accepted")

    recorder.reset()
    let reused = retarget.retarget(to: TrimEndpoints(start: 0, end: 0.4), at: 50, outgoing: nil)
    result.check(recorder.startArguments.isEmpty && recorder.endArguments.isEmpty, "recycled ring sampled an old animation")
    result.expect(reused?.from, TrimEndpoints(start: 0, end: 0), "recycled ring starts from its reset model")
    result.check(reused?.generation == 3, "recycling advances the generation")
    result.check(reused.map(retarget.isCurrent) == true, "pair after recycling is current")

    let progress = recorder.outgoing(beginTime: 50, duration: 1, start: { _ in 0 }, end: { time in 0.4 * (time - 50) })
    let halfway = retarget.retarget(to: TrimEndpoints(start: 0, end: 1), at: 50.5, outgoing: progress)
    result.check(recorder.startArguments == [50.5] && recorder.endArguments == [50.5], "recycled ring samples both endpoints together")
    result.expect(halfway?.from, TrimEndpoints(start: 0, end: 0.2), "halfway after recycling")
    return result
}

let required = ["pairedTime", "prestart", "finished", "recycled"]
let results = [checkPairedTime(), checkPrestart(), checkFinished(), checkRecycled()]
var gaps = 0

for name in required {
    guard let result = results.first(where: { $0.name == name }) else {
        print("MISSING \(name)")
        gaps += 1
        continue
    }
    if result.failures.isEmpty {
        print("PASS \(name)")
    } else {
        print("FAIL \(name)")
        for failure in result.failures { print("  \(failure)") }
        gaps += 1
    }
}

print("\(gaps) missing or failing of \(required.count)")
exit(gaps == 0 ? 0 : 1)
