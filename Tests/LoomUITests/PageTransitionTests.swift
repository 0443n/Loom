import AppKit
import XCTest
import LoomNavigation

final class LoomPageTransitionTests: XCTestCase {
    override func tearDown() {
        LoomNavigationStage.sectionMotion = nil
        super.tearDown()
    }

    private let geometry = LoomStageGeometry(width: 800)

    func testPushSlidesInFromTheTrailingEdgeAndRetreatsTheOutgoingPageByAThird() {
        let plan = LoomTransitionPlan(isPush: true, geometry: geometry, incoming: .init(), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(plan, expected(incomingFrom: 800, incomingTo: 0, outgoingFrom: 0, outgoingTo: -267))
    }

    func testPopRevealsThePreviousPageFromItsRetreatAndSlidesTheOutgoingPageOut() {
        let plan = LoomTransitionPlan(isPush: false, geometry: geometry, incoming: .init(insetLeft: 4), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(plan, expected(incomingFrom: -267, incomingTo: 4, outgoingFrom: 0, outgoingTo: 800))
    }

    func testInteractivePopStartsWhereTheSwipeLeftThePage() {
        let plan = LoomTransitionPlan(isPush: false, geometry: geometry, incoming: .init(), outgoing: .init(), outgoingX: 320, interactiveX: -120)
        XCTAssertEqual(plan, expected(incomingFrom: -120, incomingTo: 0, outgoingFrom: 320, outgoingTo: 800))
    }

    func testSlotInsetsNarrowTheRetreatAndScaleTheDuration() {
        let slot = LoomStageGeometry(width: 800, slotLeading: 240)
        let plan = LoomTransitionPlan(isPush: true, geometry: slot, incoming: .init(), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(plan.outgoingTo, -187)
        XCTAssertEqual(slot.scaled(0.4), 0.52, accuracy: 0.0001)
        XCTAssertNil(slot.motion(base: 0.4).timing)
    }

    func testFullSlidePushMovesTheOutgoingPageByTheWholeSlot() {
        let plan = LoomTransitionPlan(isPush: true, geometry: geometry, incoming: .init(fullSlide: true), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(plan.outgoingTo, -800)
    }

    func testKeptLeftPagesStayBesideTheirPredecessor() {
        let push = LoomTransitionPlan(isPush: true, geometry: geometry, incoming: .init(keepLeft: 300), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(push, expected(incomingFrom: 800, incomingTo: 300, outgoingFrom: 0, outgoingTo: 0))
        let leaving = LoomTransitionPlan(isPush: true, geometry: LoomStageGeometry(width: 800, exitX: 1000), incoming: .init(), outgoing: .init(keepLeft: 300), outgoingX: 300, interactiveX: nil)
        XCTAssertEqual(leaving.outgoingTo, 1000)
        let pop = LoomTransitionPlan(isPush: false, geometry: geometry, incoming: .init(), outgoing: .init(keepLeft: 300), outgoingX: 300, interactiveX: nil)
        XCTAssertEqual(pop.incomingFrom, 0)
        let whole = LoomTransitionPlan(isPush: true, geometry: geometry, incoming: .init(keepLeft: 800), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(whole.incomingTo, 0)
        XCTAssertEqual(whole.outgoingTo, -267)
    }

    func testSkinSectionMotionSetsTheShiftDurationAndCurve() {
        let timing = CAMediaTimingFunction(name: .easeOut)
        LoomNavigationStage.sectionMotion = LoomSectionMotion(duration: 0.25, timing: timing, shift: 60)
        let plan = LoomTransitionPlan(isPush: true, geometry: geometry, incoming: .init(), outgoing: .init(), outgoingX: 0, interactiveX: nil)
        XCTAssertEqual(plan.outgoingTo, -60)
        let motion = LoomStageGeometry(width: 800, slotLeading: 240).motion(base: 0.4)
        XCTAssertEqual(motion.duration, 0.25, accuracy: 0.0001)
        XCTAssertTrue(motion.timing === timing)
    }

    func testSwipeMovesBothPagesAndFadesTheActiveOne() {
        let stage = LoomNavigationStage(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let active = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let previous = NSView(frame: NSRect(x: -267, y: 0, width: 800, height: 600))
        active.wantsLayer = true
        stage.addSubview(active)
        let swipe = LoomSwipeBack()
        swipe.begin(on: stage, active: LoomPage(view: active, backdrop: NSView(), opaque: true), previous: LoomPage(view: previous, backdrop: NSView(), opaque: false))
        XCTAssertTrue(stage.subviews.first === previous)
        XCTAssertEqual(previous.subviews.count, 1)

        let available = swipe.update(on: stage, delta: 200, geometry: geometry, active: active, activeMetrics: .init(), previous: previous, previousMetrics: .init(insetLeft: 2))
        XCTAssertEqual(available, 200)
        XCTAssertEqual(active.frame.minX, 200)
        XCTAssertEqual(previous.frame.minX, -267 + 200 / 3 + 2, accuracy: 0.001)
        XCTAssertEqual(active.layer?.opacity ?? 1, 0.5, accuracy: 0.001)

        swipe.removeUnderlays()
        XCTAssertTrue(previous.subviews.isEmpty)
    }

    private func expected(incomingFrom: CGFloat, incomingTo: CGFloat, outgoingFrom: CGFloat, outgoingTo: CGFloat) -> LoomTransitionPlan {
        LoomTransitionPlan(incomingFrom: incomingFrom, incomingTo: incomingTo, outgoingFrom: outgoingFrom, outgoingTo: outgoingTo)
    }
}
