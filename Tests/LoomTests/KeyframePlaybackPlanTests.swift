import LoomCoreAnimation
import XCTest

final class KeyframePlaybackPlanTests: XCTestCase {
    func testRejectedEventCallsCompletionWithoutMirroringOrForgetting() {
        var events: [String] = []
        let played = LoomKeyframePlaybackPlan.play(
            targets: [.play("a", on: "layerA")],
            completion: { events.append("done") },
            handleEvent: {
                events.append("handle")
                return false
            },
            mirror: { _, _, _ in
                events.append("mirror")
                return true
            },
            forgetMirrors: { events.append("forget") }
        )
        XCTAssertFalse(played)
        XCTAssertEqual(events, ["handle", "done"])
    }

    func testFirstMirroredTargetClaimsCompletionAndNilLayersAreSkipped() {
        var events: [String] = []
        var captured: (() -> Void)?
        let targets: [LoomKeyframePlaybackTarget<String>] = [
            .play("nilLayer", on: nil),
            .play("first", on: "layer1", flippedParent: false),
            .hold("second", on: "layer2")
        ]
        let played = LoomKeyframePlaybackPlan.play(
            targets: targets,
            completion: { events.append("done") },
            handleEvent: {
                events.append("handle")
                return true
            },
            mirror: { target, layer, completion in
                events.append("mirror:\(target.carrier):\(layer):\(target.flippedParent):\(target.holdsLastFrame):\(completion != nil)")
                if completion != nil { captured = completion }
                return true
            },
            forgetMirrors: { events.append("forget") }
        )
        XCTAssertTrue(played)
        XCTAssertEqual(events, [
            "handle",
            "mirror:first:layer1:false:false:true",
            "mirror:second:layer2:true:true:false",
            "forget"
        ])
        captured?()
        XCTAssertEqual(events.last, "done")
    }

    func testUnplayedAndEmptyTargetsRunCompletionAfterForgetMirrors() {
        var events: [String] = []
        let failed = LoomKeyframePlaybackPlan.play(
            targets: [.play("a", on: "layerA"), .hold("b", on: "layerB")],
            completion: { events.append("done") },
            handleEvent: { true },
            mirror: { target, _, completion in
                events.append("mirror:\(target.carrier):\(completion != nil)")
                return false
            },
            forgetMirrors: { events.append("forget") }
        )
        XCTAssertFalse(failed)
        XCTAssertEqual(events, ["mirror:a:true", "mirror:b:true", "forget", "done"])

        events.removeAll()
        let empty = LoomKeyframePlaybackPlan.play(
            targets: [LoomKeyframePlaybackTarget<String>](),
            completion: { events.append("done") },
            handleEvent: { true },
            mirror: { _, _, _ in true },
            forgetMirrors: { events.append("forget") }
        )
        XCTAssertFalse(empty)
        XCTAssertEqual(events, ["forget", "done"])
    }
}
