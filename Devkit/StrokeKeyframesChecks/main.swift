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

    mutating func expect(_ actual: Double?, _ expected: Double, _ label: String, tolerance: Double = 1e-9) {
        guard let actual else {
            failures.append("\(label): expected \(expected), got nil")
            return
        }
        check(abs(actual - expected) <= tolerance, "\(label): expected \(expected), got \(actual)")
    }
}

let epsilon = 1e-9

func checkHold() -> CaseResult {
    var result = CaseResult(name: "hold")
    guard let track = StrokeKeyframes(
        keyTimes: [0, 0.4, 0.5, 1],
        values: [0, 0, 0.8, 1],
        segments: [.hold, .linear, .eased(.easeOut)]
    ) else {
        result.check(false, "valid hold track rejected")
        return result
    }
    result.expect(track.value(at: 0), 0, "hold start")
    result.expect(track.value(at: 0.2), 0, "hold middle")
    result.expect(track.value(at: 0.4 - epsilon), 0, "hold just before key")
    result.expect(track.value(at: 0.45), 0.4, "fast draw midpoint")

    guard let stepped = StrokeKeyframes(keyTimes: [0, 0.5, 1], values: [0.2, 0.6, 1], segments: [.hold, .hold]) else {
        result.check(false, "valid stepped track rejected")
        return result
    }
    result.expect(stepped.value(at: 0.5 - epsilon), 0.2, "step before key")
    result.expect(stepped.value(at: 0.5), 0.6, "step at key")
    result.expect(stepped.value(at: 0.5 + epsilon), 0.6, "step after key")
    result.expect(stepped.value(at: 1), 1, "step last frame")
    return result
}

func checkBoundary() -> CaseResult {
    var result = CaseResult(name: "boundary")
    guard let track = StrokeKeyframes(
        keyTimes: [0, 0.1, 0.7, 1],
        values: [0, 0.5, 0.6, 1],
        segments: [.linear, .linear, .linear]
    ) else {
        result.check(false, "valid nonuniform track rejected")
        return result
    }
    result.expect(track.value(at: 0.05), 0.25, "first segment midpoint")
    result.expect(track.value(at: 0.1 - epsilon), 0.5, "just before key", tolerance: 1e-7)
    result.expect(track.value(at: 0.1), 0.5, "at key")
    result.expect(track.value(at: 0.1 + epsilon), 0.5, "just after key", tolerance: 1e-7)
    result.expect(track.value(at: 0.4), 0.55, "long middle segment")
    result.expect(track.value(at: 0.85), 0.8, "last segment midpoint")
    result.expect(track.value(at: 1), 1, "last frame")
    result.expect(track.value(at: 1.5), 1, "past the end clamps")
    result.expect(track.value(at: -0.5), 0, "before the start clamps")

    result.check(track.segmentIndex(at: 0.1 - epsilon) == 0, "segment before key")
    result.check(track.segmentIndex(at: 0.1) == 1, "segment at key")
    result.check(track.segmentIndex(at: 1) == 2, "segment at last frame")

    let fresh = track.value(at: 0.85)
    _ = track.value(at: 0.05)
    result.expect(track.value(at: 0.85), fresh ?? .nan, "skipped interval matches a fresh sample")
    result.check(track.value(at: .nan) == nil, "NaN progress sampled")
    return result
}

func checkEased() -> CaseResult {
    var result = CaseResult(name: "eased")
    guard let linearCurve = StrokeKeyframes.Easing(x1: 1.0 / 3, y1: 1.0 / 3, x2: 2.0 / 3, y2: 2.0 / 3) else {
        result.check(false, "valid linear curve rejected")
        return result
    }
    for x in [0.0, 0.1, 0.25, 0.5, 0.9, 1.0] {
        result.expect(linearCurve.value(at: x), x, "linear bezier at \(x)", tolerance: 1e-9)
    }

    result.expect(StrokeKeyframes.Easing.easeIn.value(at: 0.6575), 0.5, "ease in at bezier s = 0.5")
    result.expect(StrokeKeyframes.Easing.easeInOut.value(at: 0.5), 0.5, "ease in-out symmetric midpoint")
    result.check((StrokeKeyframes.Easing.easeInOut.value(at: 0.25)) < 0.25, "ease in-out starts slow")

    guard let track = StrokeKeyframes(
        keyTimes: [0, 0.2, 1],
        values: [0, 0.8, 1],
        segments: [.linear, .eased(.easeIn)]
    ) else {
        result.check(false, "valid eased track rejected")
        return result
    }
    result.expect(track.value(at: 0.2), 0.8, "eased segment starts at key value")
    result.expect(track.value(at: 0.2 + 0.6575 * 0.8), 0.9, "eased segment uses local progress")
    result.expect(track.value(at: 1), 1, "eased segment ends at key value")

    var previous = -Double.infinity
    var monotonic = true
    for step in 0...200 {
        let value = track.value(at: Double(step) / 200) ?? .nan
        if !(value >= previous) { monotonic = false }
        previous = value
    }
    result.check(monotonic, "track is monotonic for increasing values")
    return result
}

func checkInvalidTimes() -> CaseResult {
    var result = CaseResult(name: "invalidTimes")
    result.check(StrokeKeyframes(keyTimes: [0, 0.5, 0.5, 1], values: [0, 1, 2, 3], segments: [.linear, .linear, .linear]) == nil, "duplicate time accepted")
    result.check(StrokeKeyframes(keyTimes: [0, 0.6, 0.4, 1], values: [0, 1, 2, 3], segments: [.linear, .linear, .linear]) == nil, "decreasing time accepted")
    result.check(StrokeKeyframes(keyTimes: [0, .nan, 1], values: [0, 1, 2], segments: [.linear, .linear]) == nil, "NaN time accepted")
    result.check(StrokeKeyframes(keyTimes: [0, .infinity], values: [0, 1], segments: [.linear]) == nil, "infinite time accepted")
    result.check(StrokeKeyframes(keyTimes: [0.1, 1], values: [0, 1], segments: [.linear]) == nil, "nonzero first time accepted")
    result.check(StrokeKeyframes(keyTimes: [0, 0.9], values: [0, 1], segments: [.linear]) == nil, "last time below one accepted")
    result.check(StrokeKeyframes(keyTimes: [0, 1], values: [0, .nan], segments: [.linear]) == nil, "NaN value accepted")
    result.check(StrokeKeyframes(keyTimes: [0, 1], values: [0, 1], segments: []) == nil, "segment count mismatch accepted")
    result.check(StrokeKeyframes(keyTimes: [0], values: [0], segments: []) == nil, "single key accepted")
    result.check(StrokeKeyframes.Easing(x1: 1.5, y1: 0, x2: 0.5, y2: 1) == nil, "control x outside 0...1 accepted")
    result.check(StrokeKeyframes.Easing(x1: 0.5, y1: .nan, x2: 0.5, y2: 1) == nil, "NaN control accepted")
    return result
}

let required = ["hold", "boundary", "eased", "invalidTimes"]
let results = [checkHold(), checkBoundary(), checkEased(), checkInvalidTimes()]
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
