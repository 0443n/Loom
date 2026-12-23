import XCTest
@testable import LoomCore

final class ControlKeyframeTimelineTests: XCTestCase {
    private func makeKeyframes(
        params: [String: [Double]] = ["width": [0, 100]],
        events: [LoomKeyframeEvent] = [],
        times: [Double]? = nil,
        duration: Double = 1.0,
        repeatCount: Float = 1,
        autoreverse: Bool = false,
        offset: Double = 0,
        timing: LoomTiming = .named("linear"),
        curves: [LoomTiming]? = nil
    ) -> LoomKeyframes {
        var keyframes = LoomKeyframes(values: [:], duration: duration, repeatCount: repeatCount, autoreverse: autoreverse, delay: 0, timing: timing)
        keyframes.params = params
        keyframes.events = events
        keyframes.times = times
        keyframes.offset = offset
        keyframes.curves = curves
        return keyframes
    }

    func testLinearInterpolationAndDeduplication() {
        var timeline = LoomControlKeyframeTimeline(makeKeyframes(), start: 10)
        XCTAssertEqual(timeline.step(at: 9, reduced: false).values?["width"], 0)
        XCTAssertNil(timeline.step(at: 9.5, reduced: false).values)
        XCTAssertEqual(timeline.step(at: 10.5, reduced: false).values?["width"] ?? -1, 50, accuracy: 0.001)
        XCTAssertFalse(timeline.finished)
        timeline.redeliver()
        XCTAssertEqual(timeline.step(at: 10.5, reduced: false).values?["width"] ?? -1, 50, accuracy: 0.001)
        XCTAssertEqual(timeline.step(at: 11, reduced: false).values?["width"] ?? -1, 100, accuracy: 0.001)
        XCTAssertTrue(timeline.finished)
    }

    func testBezierTimingAndPerSegmentCurves() {
        let easeOut = makeKeyframes(timing: .named("easeOut"))
        var timeline = LoomControlKeyframeTimeline(easeOut, start: 0)
        let mid = timeline.step(at: 0.5, reduced: false).values?["width"] ?? 0
        XCTAssertGreaterThan(mid, 60)

        let segmented = makeKeyframes(
            params: ["x": [0, 50, 100]],
            times: [0, 0.25, 1.0],
            curves: [.named("linear"), .bezier(0, 0, 1, 1)]
        )
        var segTimeline = LoomControlKeyframeTimeline(segmented, start: 0)
        XCTAssertEqual(segTimeline.step(at: 0.125, reduced: false).values?["x"] ?? -1, 25, accuracy: 0.001)
        XCTAssertEqual(segTimeline.step(at: 0.625, reduced: false).values?["x"] ?? -1, 75, accuracy: 0.001)
    }

    func testAutoreverseRepeatOffsetAndEvents() {
        let events = [
            LoomKeyframeEvent(at: 0.25, name: "quarter"),
            LoomKeyframeEvent(at: 0.9, name: "late")
        ]
        var timeline = LoomControlKeyframeTimeline(
            makeKeyframes(events: events, duration: 2.0, repeatCount: 2, autoreverse: true, offset: 0.5),
            start: 0
        )
        let first = timeline.step(at: 0.0, reduced: false)
        XCTAssertEqual(first.values?["width"] ?? -1, 25, accuracy: 0.001)
        XCTAssertEqual(first.events.map(\.name), ["quarter"])

        let back = timeline.step(at: 2.5, reduced: false)
        XCTAssertEqual(back.values?["width"] ?? -1, 50, accuracy: 0.001)
        XCTAssertEqual(back.events.map(\.name), ["late"])

        let end = timeline.step(at: 8.0, reduced: false)
        XCTAssertTrue(timeline.finished)
        XCTAssertEqual(end.values?["width"] ?? -1, 0, accuracy: 0.001)
        XCTAssertTrue(end.events.isEmpty)
    }

    func testInfiniteRepeatAndReducedMotion() {
        var infinite = LoomControlKeyframeTimeline(
            makeKeyframes(duration: 1.0, repeatCount: .infinity),
            start: 0
        )
        let sample = infinite.step(at: 5.25, reduced: false)
        XCTAssertFalse(infinite.finished)
        XCTAssertEqual(sample.values?["width"] ?? -1, 25, accuracy: 0.001)

        var reduced = LoomControlKeyframeTimeline(
            makeKeyframes(events: [LoomKeyframeEvent(at: 0.5, name: "mid")]),
            start: 0
        )
        let settled = reduced.step(at: 0.1, reduced: true)
        XCTAssertTrue(reduced.finished)
        XCTAssertEqual(settled.values?["width"] ?? -1, 100, accuracy: 0.001)
        XCTAssertTrue(settled.events.isEmpty)
    }
}
