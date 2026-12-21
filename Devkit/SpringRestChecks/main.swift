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
}

struct Sample {
    let time: Double
    let position: Double
    let velocity: Double
}

func referenceTrace(mass: Double, stiffness: Double, damping: Double, x0: Double, v0: Double, until end: Double) -> [Sample] {
    let step = 1e-4
    func acceleration(_ x: Double, _ v: Double) -> Double {
        (-stiffness * x - damping * v) / mass
    }
    var x = x0
    var v = v0
    var samples = [Sample(time: 0, position: x, velocity: v)]
    let count = Int((end / step).rounded(.up))
    samples.reserveCapacity(count + 1)
    for index in 1...count {
        let k1x = v, k1v = acceleration(x, v)
        let k2x = v + 0.5 * step * k1v, k2v = acceleration(x + 0.5 * step * k1x, v + 0.5 * step * k1v)
        let k3x = v + 0.5 * step * k2v, k3v = acceleration(x + 0.5 * step * k2x, v + 0.5 * step * k2v)
        let k4x = v + step * k3v, k4v = acceleration(x + step * k3x, v + step * k3v)
        x += step / 6 * (k1x + 2 * k2x + 2 * k3x + k4x)
        v += step / 6 * (k1v + 2 * k2v + 2 * k3v + k4v)
        samples.append(Sample(time: Double(index) * step, position: x, velocity: v))
    }
    return samples
}

func settledTime(_ result: SpringRest.Result?) -> Double? {
    if case let .settled(at: time)? = result { return time }
    return nil
}

func checkRest(
    _ result: inout CaseResult,
    _ label: String,
    mass: Double, stiffness: Double, damping: Double, x0: Double, v0: Double,
    displacementTolerance: Double, speedTolerance: Double
) -> (rest: Double, trace: [Sample])? {
    guard let spring = SpringRest(mass: mass, stiffness: stiffness, damping: damping, displacement: x0, initialVelocity: v0) else {
        result.check(false, "\(label): valid spring rejected")
        return nil
    }
    guard let rest = settledTime(spring.restTime(displacementTolerance: displacementTolerance, speedTolerance: speedTolerance)) else {
        result.check(false, "\(label): expected a finite rest time")
        return nil
    }
    let trace = referenceTrace(mass: mass, stiffness: stiffness, damping: damping, x0: x0, v0: v0, until: rest + 3)
    let slack = 1 + 1e-6
    var worstPosition = 0.0
    var worstVelocity = 0.0
    for sample in trace where sample.time >= rest {
        worstPosition = max(worstPosition, abs(sample.position))
        worstVelocity = max(worstVelocity, abs(sample.velocity))
    }
    result.check(worstPosition <= displacementTolerance * slack, "\(label): displacement \(worstPosition) after rest \(rest) exceeds \(displacementTolerance)")
    result.check(worstVelocity <= speedTolerance * slack, "\(label): speed \(worstVelocity) after rest \(rest) exceeds \(speedTolerance)")
    return (rest, trace)
}

func checkCrossing() -> CaseResult {
    var result = CaseResult(name: "crossing")
    guard let (rest, trace) = checkRest(
        &result, "underdamped",
        mass: 1, stiffness: 100, damping: 4, x0: 1, v0: 0,
        displacementTolerance: 1e-3, speedTolerance: 1e-2
    ) else { return result }

    guard let crossing = trace.first(where: { $0.position <= 0 })?.time else {
        result.check(false, "reference trace never crosses the target")
        return result
    }
    result.check(rest > crossing, "rest \(rest) does not wait past the first crossing \(crossing)")
    let laterPeak = trace.filter { $0.time > crossing }.map { abs($0.position) }.max() ?? 0
    result.check(laterPeak > 1e-3, "stopping at the first crossing would not cut off an oscillation")

    guard let (kicked, _) = checkRest(
        &result, "zero displacement with velocity",
        mass: 1, stiffness: 100, damping: 4, x0: 0, v0: 5,
        displacementTolerance: 1e-3, speedTolerance: 1e-2
    ) else { return result }
    result.check(kicked > 0, "a spring kicked from rest settles immediately")

    guard let (tighter, _) = checkRest(
        &result, "tighter tolerance",
        mass: 1, stiffness: 100, damping: 4, x0: 1, v0: 0,
        displacementTolerance: 1e-6, speedTolerance: 1e-5
    ) else { return result }
    result.check(tighter > rest, "tighter tolerance \(tighter) does not extend rest \(rest)")
    return result
}

func checkCritical() -> CaseResult {
    var result = CaseResult(name: "critical")
    _ = checkRest(
        &result, "critical from rest",
        mass: 1, stiffness: 16, damping: 8, x0: 1, v0: 0,
        displacementTolerance: 1e-3, speedTolerance: 1e-2
    )
    if let (_, trace) = checkRest(
        &result, "critical overshoot",
        mass: 1, stiffness: 16, damping: 8, x0: 1, v0: -12,
        displacementTolerance: 1e-4, speedTolerance: 1e-3
    ) {
        result.check(trace.contains { $0.position < -1e-4 }, "critical case with a strong kick does not overshoot")
    }
    _ = checkRest(
        &result, "critical heavy mass",
        mass: 4, stiffness: 9, damping: 12, x0: -2, v0: 3,
        displacementTolerance: 1e-3, speedTolerance: 1e-3
    )
    return result
}

func checkSlowTail() -> CaseResult {
    var result = CaseResult(name: "slowTail")
    guard let (rest, trace) = checkRest(
        &result, "overdamped",
        mass: 1, stiffness: 1, damping: 10, x0: 1, v0: 0,
        displacementTolerance: 1e-3, speedTolerance: 1e-3
    ) else { return result }
    let lastOutside = trace.last(where: { abs($0.position) > 1e-3 })?.time ?? 0
    result.check(rest >= lastOutside, "rest \(rest) ends before the slow tail at \(lastOutside)")
    result.check(rest > 60, "slow tail rest \(rest) is implausibly early")

    _ = checkRest(
        &result, "overdamped with opposing kick",
        mass: 1, stiffness: 4, damping: 6, x0: 1, v0: -8,
        displacementTolerance: 1e-4, speedTolerance: 1e-4
    )
    return result
}

func checkUndamped() -> CaseResult {
    var result = CaseResult(name: "undamped")
    let ringing = SpringRest(mass: 1, stiffness: 16, damping: 0, displacement: 1, initialVelocity: 0)
    result.check(ringing?.restTime(displacementTolerance: 1e-3, speedTolerance: 1e-3) == .nonsettling, "undamped spring reported as settling")
    let kicked = SpringRest(mass: 1, stiffness: 16, damping: 0, displacement: 0, initialVelocity: 1)
    result.check(kicked?.restTime(displacementTolerance: 1e-3, speedTolerance: 1e-3) == .nonsettling, "kicked undamped spring reported as settling")
    let still = SpringRest(mass: 1, stiffness: 16, damping: 0, displacement: 0, initialVelocity: 0)
    result.check(still?.restTime(displacementTolerance: 1e-3, speedTolerance: 1e-3) == .settled(at: 0), "spring at rest does not settle at zero")

    result.check(SpringRest(mass: 0, stiffness: 1, damping: 1, displacement: 1, initialVelocity: 0) == nil, "zero mass accepted")
    result.check(SpringRest(mass: 1, stiffness: -1, damping: 1, displacement: 1, initialVelocity: 0) == nil, "negative stiffness accepted")
    result.check(SpringRest(mass: 1, stiffness: 1, damping: -1, displacement: 1, initialVelocity: 0) == nil, "negative damping accepted")
    result.check(SpringRest(mass: 1, stiffness: 1, damping: .nan, displacement: 1, initialVelocity: 0) == nil, "NaN damping accepted")
    let valid = SpringRest(mass: 1, stiffness: 1, damping: 1, displacement: 1, initialVelocity: 0)
    result.check(valid?.restTime(displacementTolerance: 0, speedTolerance: 1) == nil, "zero tolerance accepted")
    return result
}

let required = ["crossing", "critical", "slowTail", "undamped"]
let results = [checkCrossing(), checkCritical(), checkSlowTail(), checkUndamped()]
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
