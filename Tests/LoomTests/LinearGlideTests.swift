import LoomCore
import XCTest

final class LinearGlideTests: XCTestCase {
    private let linear = LoomCurve(kind: .timing("linear"), duration: 0.4, delay: 0), knob = CGSize(width: 10, height: 6)

    private func parts(_ value: CGFloat, width: CGFloat = 200, height: CGFloat = 20, _ options: [String: Value] = [:], insets: Insets = Insets(), knob: CGSize? = nil) -> LoomLinearParts {
        var geometry = LoomLinearGeometry()
        geometry.options = LoomLinearOptions(.record(options))
        geometry.insets = insets
        return geometry.parts(at: value, in: CGRect(x: 0, y: 0, width: width, height: height), scale: 2, scrubber: knob)
    }

    func testOneValueGivesEveryPart() {
        let options: [String: Value] = ["align": .string("center"), "fetching": .double(0.7), "preview": .double(0.6),
                                        "ranges": .list([.list([.double(0.4), .double(0.8)]), .list([.double(0.9), .double(1)])])]
        let shown = parts(0.503, options, insets: Insets(top: 0, leading: 20, bottom: 0, trailing: 30), knob: knob)
        XCTAssertEqual(shown.container, CGRect(x: 20, y: 8, width: 150, height: 4))
        XCTAssertEqual(shown.fetching, CGRect(x: 0, y: 0, width: 105, height: 4))
        XCTAssertEqual(shown.ranges.map(\.minX), [60])
        XCTAssertEqual(shown.preview, CGRect(x: 0, y: 0, width: 90, height: 4))
        XCTAssertEqual(shown.progress, CGRect(x: 0, y: 0, width: 75, height: 4))
        XCTAssertEqual(shown.scrubber, CGRect(x: 90, y: 7, width: 10, height: 6))
        let later = parts(0.6, options)
        XCTAssertTrue(later.preview == nil && later.scrubber == nil)
    }

    func testAPlayedBarReachesBothEndsWithHalfOfItsScrubberOutside() {
        let shown = parts(0.5, insets: Insets(top: 0, leading: 20, bottom: 0, trailing: 30), knob: knob)
        for (fraction, width, x) in [(0, 0, 15), (0.5, 75, 90), (1, 150, 165)] as [(CGFloat, CGFloat, CGFloat)] {
            let played = shown.played(fraction)
            XCTAssertEqual(played.progress, CGRect(x: 0, y: 0, width: width, height: 4))
            XCTAssertEqual(played.scrubber, CGRect(x: x, y: 7, width: 10, height: 6))
            XCTAssertEqual(played.container, shown.container)
        }
    }

    func testOnlyAChangeWithACurveFromAShownBarGlides() {
        XCTAssertNil(LoomLinearGlide(from: nil, to: parts(0.8), curve: linear, at: 0))
        XCTAssertNil(LoomLinearGlide(from: parts(0.2), to: parts(0.8), curve: nil, at: 0))
        XCTAssertNil(LoomLinearGlide(from: parts(0.2, knob: knob), to: parts(0.2, ["fetching": .double(1)], knob: knob), curve: linear, at: 0))
        XCTAssertNotNil(LoomLinearGlide(from: parts(0.2), to: parts(0.8), curve: linear, at: 0))
    }

    func testTheWidthFollowsTheCurveAndTheScrubberIsThereAfterAFifthOfASecond() throws {
        let end = parts(0.8, height: 40, knob: knob), glide = try XCTUnwrap(LoomLinearGlide(from: parts(0.2, knob: knob), to: end, curve: linear, at: 5))
        for (time, width, x, y) in [(5, 40, 35, 7), (5.1, 70, 95, 12), (5.2, 100, 155, 17), (5.4, 160, 155, 17)] as [(Double, CGFloat, CGFloat, CGFloat)] {
            let shown = glide.place(end, at: time)
            XCTAssertEqual(shown.progress.width, width, accuracy: 1e-6)
            XCTAssertEqual(shown.scrubber?.minX ?? 0, x, accuracy: 1e-6)
            XCTAssertEqual(shown.scrubber?.minY ?? 0, y, accuracy: 1e-6)
        }
        XCTAssertFalse(glide.isOver(at: 5.39))
        XCTAssertTrue(glide.isOver(at: 5.41))
    }

    func testAShortOrLateCurveWaitsForBothParts() throws {
        func over(_ curve: LoomCurve, knob: CGSize? = nil) throws -> LoomLinearGlide {
            try XCTUnwrap(LoomLinearGlide(from: parts(0.2, knob: knob), to: parts(0.8, knob: knob), curve: curve, at: 0))
        }
        let short = LoomCurve(kind: .timing("linear"), duration: 0.1, delay: 0), late = LoomCurve(kind: .timing("linear"), duration: 0.1, delay: 0.3)
        XCTAssertTrue(try over(short).isOver(at: 0.11))
        XCTAssertFalse(try over(short, knob: knob).isOver(at: 0.19))
        XCTAssertTrue(try over(short, knob: knob).isOver(at: 0.21))
        XCTAssertFalse(try over(late, knob: knob).isOver(at: 0.39))
        XCTAssertTrue(try over(late, knob: knob).isOver(at: 0.41))
    }

    func testAChangeInTheMiddleStartsFromWhatIsOnTheScreen() throws {
        let end = parts(0.8, knob: knob), first = try XCTUnwrap(LoomLinearGlide(from: parts(0.2, knob: knob), to: end, curve: linear, at: 0))
        let next = parts(0.1, knob: knob), second = try XCTUnwrap(LoomLinearGlide(from: first.place(end, at: 0.1), to: next, curve: linear, at: 0.1))
        XCTAssertEqual(second.place(next, at: 0.1).progress.width, 70, accuracy: 1e-6)
        XCTAssertEqual(second.place(next, at: 0.1).scrubber?.minX ?? 0, 95, accuracy: 1e-6)
        XCTAssertEqual(second.place(next, at: 0.3).progress.width, 45, accuracy: 1e-6)
        XCTAssertEqual(second.place(next, at: 0.6).progress.width, 20)
    }

    func testABarThatChangesItsOwnWidthKeepsTheTrackItIsGiven() throws {
        let end = parts(0.8, width: 100), glide = try XCTUnwrap(LoomLinearGlide(from: parts(0.4), to: end, curve: linear, at: 0))
        XCTAssertNil(glide.width)
        let shown = glide.place(parts(0.8, width: 150), at: 0.2)
        XCTAssertEqual(shown.container.width, 150)
        XCTAssertEqual(shown.progress.width, 80)
    }

    func testTheScrubberKeepsNamedAndBezierTimingAndIsLinearForASpring() throws {
        func curves(_ kind: LoomCurve.Kind) throws -> (width: LoomCurve?, scrubber: LoomCurve?) {
            let glide = try XCTUnwrap(LoomLinearGlide(from: parts(0.2, knob: knob), to: parts(0.8, knob: knob), curve: LoomCurve(kind: kind, duration: 1, delay: 0.5), at: 0))
            return (glide.width, glide.scrubber)
        }
        for (kind, slide) in [(.timing("easeOut"), .timing("easeOut")), (.bezier(0.1, 0, 0.8, 1), .bezier(0.1, 0, 0.8, 1)),
                              (.spring(mass: 1, stiffness: 80, damping: 7), .timing("linear"))] as [(LoomCurve.Kind, LoomCurve.Kind)] {
            XCTAssertEqual(try curves(kind).width, LoomCurve(kind: kind, duration: 1, delay: 0.5))
            XCTAssertEqual(try curves(kind).scrubber, LoomCurve(kind: slide, duration: 0.2, delay: 0))
        }
        let still = try XCTUnwrap(LoomLinearGlide(from: parts(0.01, knob: knob), to: parts(0.02, knob: knob), curve: linear, at: 0))
        XCTAssertNil(still.scrubber)
        XCTAssertEqual(still.place(still.to, at: 0).scrubber?.minX, 0)
    }

    func testASpringThatSwingsPastTheStartLeavesNoNegativeWidth() throws {
        let spring = LoomCurve.spring(response: 0.4, bounce: 0.6), end = parts(0)
        let glide = try XCTUnwrap(LoomLinearGlide(from: parts(0.5), to: end, curve: spring, at: 0))
        let widths = (0...40).map { glide.place(end, at: Double($0) / 40 * spring.duration).progress.size.width }
        XCTAssertTrue(widths.allSatisfy { $0 >= 0 } && widths.contains(0) && widths[0] == 100)
    }
}
