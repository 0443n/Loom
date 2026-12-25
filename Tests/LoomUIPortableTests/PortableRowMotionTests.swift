#if LOOM_PORTABLE
import Foundation
import LoomCompiler
import LoomCore
@testable import LoomNavigation
@testable import LoomUI
import XCTest

final class PortableRowMotionTests: XCTestCase {
    private final class Surface: LoomViewSurface {
        private struct Move {
            let start: Double
            let duration: Double
            let offset: CGFloat
            let curve: LoomTimingCurve
        }

        let session: LoomLayoutSession
        var inputCaptureHint: String?
        var pinTiming: LoomTiming?
        private(set) var cuts: [(row: ObjectIdentifier, height: CGFloat)] = []
        private(set) var fades: [AnyHashable: CGRect] = [:]
        var moving: Set<String> = []
        private var moves: [ObjectIdentifier: Move] = [:]

        init(_ request: LoomViewSurfaceRequest) { session = LoomPlainSurface(request).session }

        func wear(_ theme: LoomTheme) {}

        func shownFrame(of row: Element) -> (frame: CGRect, isClipped: Bool) {
            (RenderedInspection.frame(row) { _ in nil }.offsetBy(dx: 0, dy: rowShift(of: row)), cuts.contains { $0.row == ObjectIdentifier(row) })
        }

        func rowShift(of element: Element) -> CGFloat {
            sequence(first: element, next: \.parent).compactMap { moves[ObjectIdentifier($0)] }.reduce(0) { shift, move in
                shift + move.offset * CGFloat(1 - move.curve.value(at: (LoomHostMotion.now() - move.start) / move.duration))
            }
        }

        func movesItself(_ element: Element) -> Bool { moving.contains(element.style.id) }

        func moveRow(_ row: Element, by offset: CGFloat?, fades: Bool, from height: CGFloat?, duration: Double, curve: String) {
            if let offset { moves[ObjectIdentifier(row)] = Move(start: LoomHostMotion.now(), duration: duration, offset: offset, curve: LoomTimingCurve(.named(curve))) }
            if let height { cuts.append((ObjectIdentifier(row), height)) }
        }

        func ghost(of row: Element) -> AnyObject? { row }
        func fade(_ ghost: AnyObject, as id: AnyHashable, in frame: CGRect, duration: Double) { fades[id] = frame }
        func releaseRowPins(duration: Double, timing: LoomTiming) { pinTiming = timing }
    }

    private static let row = """
    HStack(spacing: 0) {
        Rect().frame(width: lead, height: 20)
        Media("view").frame(width: 20, height: 20).cornerRadius(10)
        Media("plain").frame(width: 20, height: 20)
    }.opacity(0.5).id("row-\\(row)")
    """
    private static let stack = "state rows = [1, 2, 3]\nstate lead = 10\nstate head = 0\nVStack(alignment: .leading, spacing: 0) {\nRect().frame(width: 10, height: head)\nfor row in rows key row { \(row) }\nSpacer()\n}.frame(width: 200, height: 100)"
    private static let scroll = "state rows = [1, 2, 3, 4, 5, 6, 7, 8]\nstate lead = 10\nScroll { VStack(spacing: 0) { for row in rows key row { \(row) } } }.frame(width: 200, height: 100).id(\"list\")"
    private static let message = """
    state head = 0
    state lines = 1
    state width = 60
    VStack(alignment: .leading, spacing: 0) {
        Rect().frame(width: 10, height: head)
        VStack(alignment: .leading, spacing: 0) {
            Rect().frame(width: width, height: 20).id("text")
            if lines > 1 { Rect().frame(width: 60, height: 30).id("more") }
            HStack(spacing: 0) {
                Rect().frame(width: 20, height: 10).id("time")
                Media("view").frame(width: 20, height: 10).id("check")
            }.id("foot")
            Rect().frame(width: 20, height: 10).animation(0.25).id("mark")
        }.background("#3366ff").id("row-1")
        Rect().frame(width: 10, height: 10).id("row-2")
        Spacer()
    }.frame(width: 200, height: 100)
    """

    private var now = 0.0
    private let window = LoomViewWindow(size: CGSize(width: 200, height: 200))

    override func setUp() {
        super.setUp()
        now = max(LoomHostClock.now, LoomHostMotion.latest)
        LoomHostMotion.now = { [unowned self] in self.now }
        LoomView.makeSurface = { Surface($0) }
    }

    override func tearDown() {
        window.root.subviews.forEach { $0.removeFromSuperview() }
        now += 30
        LoomHostMotion.advance(to: now)
        LoomHostMotion.now = { LoomHostClock.now }
        LoomView.makeSurface = nil
        super.tearDown()
    }

    private func pass(_ seconds: Double) {
        now += seconds
        LoomHostMotion.advance(to: now)
    }

    private func view(_ source: String = PortableRowMotionTests.stack) throws -> LoomView {
        let view = LoomView(document: try LoomCompiler.compile(source), context: LoomUIContext(theme: .light, localize: { $0 }), frame: CGRect(x: 0, y: 0, width: 200, height: 100), trust: .app)
        view.media = { element, _ in
            let hosted = LoomHostView(frame: .zero)
            (hosted.backgroundColor, hosted.maskedCorners) = (.black, .layerMinXMinYCorner)
            return LoomHostedControl(hosted, opacity: element.style.image == "view")
        }
        window.root.addSubview(view)
        view.updateNow()
        return view
    }

    private func motion(_ curve: String = "linear") throws -> LoomRowMotion {
        LoomRowMotion(policy: LoomRowMotionPolicy(document: try LoomCompiler.compile("""
        meta duration = 0.4
        meta curve = "\(curve)"
        func flag(bits, place) = floor(bits / place) % 2 == 1
        state entryDirectives = map(range(128), bits => (flag(bits, 4) && flag(bits, 1) ? 1 : 0) + (flag(bits, 8) && !flag(bits, 4) ? 2 : 0) + (flag(bits, 32) ? 4 : 0))
        state clippingDirectives = map(range(32), bits => flag(bits, 8) || flag(bits, 16))
        Spacer()
        """)))
    }

    private func rows(_ view: LoomView) -> [AnyHashable: Element] {
        Dictionary(uniqueKeysWithValues: (0 ... 9).compactMap { row in view.element(id: "row-\(row)").map { (AnyHashable(row), $0) } })
    }

    private func change(_ view: LoomView, _ motion: LoomRowMotion, _ plan: LoomRowMotionPlan, reshaping: Set<AnyHashable> = [], _ change: () -> Void) {
        motion.begin(view: view, removing: plan.fadeOut, reshaping: reshaping, rows: { self.rows(view) })
        change()
        motion.end(plan, view: view, rows: { self.rows(view) })
    }

    private func reshape(_ state: [String: Int], in view: LoomView, _ motion: LoomRowMotion, reshaping: Set<AnyHashable> = [1], anchor: AnyHashable? = nil) {
        change(view, motion, LoomRowMotionPlan(slides: true, resizes: true, anchor: anchor), reshaping: reshaping) {
            state.forEach { view.runtime.set($0, .int($1)) }
            view.updateNow()
        }
    }

    private func check(_ tops: [String: CGFloat], in view: LoomView, line: UInt = #line) throws {
        for (id, top) in tops {
            let element = try XCTUnwrap(view.element(id: id), id, line: line), shown = view.nativeView(for: element)?.shownFrame ?? view.surface.shownFrame(of: element).frame
            XCTAssertEqual(shown.minY, top, accuracy: 0.01, id, line: line)
        }
    }

    private func show(_ rows: [Int], in view: LoomView) {
        view.runtime.set("rows", .list(rows.map { .int($0) }))
        view.updateNow()
    }

    private func hosted(_ row: Int, in view: LoomView) throws -> [LoomHostView] {
        try XCTUnwrap(view.element(id: "row-\(row)")).children.compactMap(view.nativeView)
    }

    private func check(_ row: Int, in view: LoomView, at top: CGFloat, line: UInt = #line) throws {
        XCTAssertEqual(view.surface.shownFrame(of: try XCTUnwrap(view.element(id: "row-\(row)"))).frame.minY, top, accuracy: 0.01, "row", line: line)
        let hosted = try hosted(row, in: view)
        XCTAssertEqual(hosted.count, 2, line: line)
        for (index, hosted) in hosted.enumerated() { XCTAssertEqual(hosted.shownFrame.minY, top, accuracy: 0.01, "hosted \(index)", line: line) }
    }

    func testWhatARowHostsMovesWithTheRow() throws {
        let view = try view(), motion = try motion()
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
        for (passed, tops) in [(0, [0, 20, 40]), (0.1, [5, 25, 45]), (0.1, [10, 30, 50])] as [(Double, [CGFloat])] {
            pass(passed)
            for row in 1 ... 3 { try check(row, in: view, at: tops[row - 1]) }
        }
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([1, 2, 3], in: view) }
        try check(1, in: view, at: 10)
        pass(0.2)
        try check(1, in: view, at: 5)
        pass(0.3)
        for row in 1 ... 3 { try check(row, in: view, at: CGFloat(row - 1) * 20) }
        XCTAssertFalse(try hosted(1, in: view).contains(where: \.isSliding))
    }

    func testAChangeBetweenTwoFramesDoesNotPartARowAndWhatItHosts() throws {
        let view = try view(), motion = try motion()
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
        pass(0.1)
        now += 0.1
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([1, 2, 3], in: view) }
        try check(1, in: view, at: 10)
        pass(0.2)
        try check(1, in: view, at: 5)
    }

    func testAViewThatSlidesSidewaysGoesOnWhenItsRowMoves() throws {
        let view = try view(), motion = try motion()
        change(view, motion, LoomRowMotionPlan(slides: true)) {
            view.runtime.set("head", .int(20))
            view.runtime.set("lead", .int(50))
            view.updateNow(movingRows: 0.2)
        }
        for (passed, left, top) in [(0, 10, 0), (0.2, 30, 10), (0.3, 50, 20)] as [(Double, CGFloat, CGFloat)] {
            pass(passed)
            try check(1, in: view, at: top)
            XCTAssertEqual(try hosted(1, in: view)[0].shownFrame.minX, left, accuracy: 0.01)
        }
    }

    func testWhatARowHostsEntersAndFadesWithTheRow() throws {
        let view = try view(), motion = try motion(), half = LoomTimingCurve(.named("easeOut")).value(at: 0.5)
        change(view, motion, LoomRowMotionPlan(slides: true, fadeIn: [4], enterOffset: [4: 30])) { show([1, 2, 3, 4], in: view) }
        try check(4, in: view, at: 90)
        XCTAssertEqual(try hosted(4, in: view).map(\.shownOpacity), [0, 0])
        XCTAssertEqual(try hosted(3, in: view).map(\.shownOpacity), [0.5, 1])
        XCTAssertFalse(try hosted(3, in: view).contains { $0.isSliding || $0.isFading })
        pass(0.2)
        try check(4, in: view, at: 75)
        for (shown, full) in zip(try hosted(4, in: view), [0.5, 1]) { XCTAssertEqual(shown.shownOpacity, full * half, accuracy: 0.001) }
        pass(0.3)
        try check(4, in: view, at: 60)
        XCTAssertEqual(try hosted(4, in: view).map(\.shownOpacity), [0.5, 1])
    }

    func testWhatARemovedRowHostedFadesOutWhereItWas() throws {
        let view = try view(), motion = try motion(), layer = try XCTUnwrap(view.layer)
        func remove() throws -> SimpleLayer {
            change(view, motion, LoomRowMotionPlan(slides: true, fadeOut: [2])) { show([1, 3], in: view) }
            return try XCTUnwrap(layer.sublayers?.last)
        }
        func bringBack() { change(view, motion, LoomRowMotionPlan(slides: true)) { show([1, 2, 3], in: view) } }
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
        pass(0.2)
        let ghost = try remove(), pictures = try XCTUnwrap(ghost.sublayers)
        for (picture, left) in zip(pictures, [10, 30] as [CGFloat]) {
            XCTAssertEqual(picture.frame.minX, left)
            XCTAssertEqual(picture.frame.minY, 30, accuracy: 0.01)
            XCTAssertEqual(picture.frame.size, CGSize(width: 20, height: 20))
        }
        XCTAssertEqual(pictures.map(\.shownOpacity), [0.5, 1])
        XCTAssertEqual(pictures.map(\.cornerRadius), [10, 0])
        XCTAssertEqual(pictures[0].maskedCorners, .layerMinXMinYCorner)
        XCTAssertTrue(pictures[0].masksToBounds)
        XCTAssertFalse(pictures.contains { $0.picture == nil })
        XCTAssertEqual((view.surface as? Surface)?.fades[2]?.minY ?? 0, 30, accuracy: 0.01)
        XCTAssertEqual(ghost.zPosition, 1)
        XCTAssertEqual(ghost.shownOpacity, 1)
        pass(0.2)
        XCTAssertEqual(ghost.shownOpacity, 1 - LoomTimingCurve(.named("easeOut")).value(at: 0.5), accuracy: 0.001)
        pass(0.3)
        XCTAssertNil(ghost.superlayer)
        bringBack()
        let second = try remove()
        XCTAssertIdentical(second.superlayer, layer)
        bringBack()
        XCTAssertNil(second.superlayer)
        try hosted(2, in: view)[0].isHidden = true
        pass(0.2)
        let third = try remove()
        XCTAssertEqual(third.sublayers?.map(\.frame.minX), [30])
        pass(0.3)
        XCTAssertIdentical(third.superlayer, layer)
        bringBack()
        XCTAssertNil(third.superlayer)
    }

    func testAViewThatAnotherHostShowsLeavesNoPictureInItsRow() throws {
        let view = try view(), motion = try motion(), layer = try XCTUnwrap(view.layer), host = LoomPresentationHost(frame: CGRect(x: 0, y: 100, width: 200, height: 20))
        window.root.addSubview(host)
        view.setPresentationHosts([(try XCTUnwrap(view.element(id: "row-2")), host)])
        for hosted in try hosted(2, in: view) { XCTAssertIdentical(hosted.superview, host) }
        let layers = layer.sublayers?.count ?? 0
        change(view, motion, LoomRowMotionPlan(slides: true, fadeOut: [2])) { show([1, 3], in: view) }
        XCTAssertEqual(layer.sublayers?.count ?? 0, layers)
    }

    func testARowThatOnlyChangesItsSizeIsCutFromItsOldHeight() throws {
        let view = try view(Self.message), motion = try motion(), surface = try XCTUnwrap(view.surface as? Surface), row = ObjectIdentifier(try XCTUnwrap(view.element(id: "row-1")))
        for (name, value, clips) in [("width", 90, [1]), ("lines", 2, [1]), ("lines", 1, [])] as [(String, Int, Set<AnyHashable>)] {
            change(view, motion, LoomRowMotionPlan(resizes: true, clips: clips)) {
                view.runtime.set(name, .int(value))
                view.updateNow()
            }
        }
        XCTAssertEqual(surface.cuts.map(\.row), [row, row])
        XCTAssertEqual(surface.cuts.map(\.height), [40, 70])
    }

    func testThePartsOfARowThatChangesItsHeightSlideFromWhereTheyWere() throws {
        let view = try view(Self.message), motion = try motion()
        reshape(["head": 10, "lines": 2], in: view, motion)
        try check(["row-1": 0, "text": 0, "more": 20, "foot": 20, "time": 20, "check": 20, "mark": 60], in: view)
        pass(0.2)
        try check(["row-1": 5, "text": 5, "more": 25, "foot": 40, "time": 40, "check": 40, "mark": 65], in: view)
        reshape(["lines": 1], in: view, motion)
        try check(["row-1": 5, "text": 5, "foot": 40, "time": 40, "check": 40, "mark": 35], in: view)
        pass(0.2)
        try check(["row-1": 7.5, "text": 7.5, "foot": 35, "time": 35, "check": 35, "mark": 37.5], in: view)
        reshape(["head": 20], in: view, motion)
        try check(["row-1": 7.5, "text": 7.5, "foot": 35, "time": 35, "check": 35], in: view)
        pass(0.4)
        try check(["row-1": 20, "text": 20, "foot": 40, "time": 40, "check": 40, "mark": 50], in: view)
    }

    func testAHeldAnchorHoldsThePartsOfARowThatChangesItsHeight() throws {
        let view = try view(Self.message), motion = try motion()
        reshape(["lines": 2], in: view, motion, anchor: 2)
        try check(["row-1": 30, "text": 30, "more": 50, "foot": 50, "time": 50, "check": 50, "mark": 90, "row-2": 70], in: view)
    }

    func testOnlyTheTopmostPartsOfAPlainRowSlideWhenItsHostDoesNotReshapeIt() throws {
        for (box, foot) in [(".background(\"#3366ff\")", 50), ("", 20)] as [(String, CGFloat)] {
            let view = try view(Self.message.replacingOccurrences(of: ".background(\"#3366ff\")", with: box)), motion = try motion()
            reshape(["lines": 2], in: view, motion, reshaping: [])
            try check(["row-1": 0, "text": 0, "more": 20, "foot": foot, "time": foot], in: view)
            view.removeFromSuperview()
        }
        let view = try view(Self.message.replacingOccurrences(of: ".background(\"#3366ff\")", with: "").replacingOccurrences(of: ".id(\"foot\")", with: ".padding(top: lines).background(\"#ffffff\").id(\"foot\")")), motion = try motion()
        reshape(["lines": 9], in: view, motion, reshaping: [])
        try check(["foot": 20, "time": 29], in: view)
    }

    func testAPartThatMovesItselfIsNotHeldASecondTime() throws {
        let view = try view(Self.message), motion = try motion()
        try XCTUnwrap(view.surface as? Surface).moving = ["foot"]
        reshape(["lines": 2], in: view, motion)
        try check(["foot": 50, "time": 50, "mark": 60], in: view)
    }

    func testAnAlternativeThatTheChangeChoosesIsNew() throws {
        let view = try view("""
        state lines = 1
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ViewThatFits {
                    Rect().frame(width: lines * 50, height: 10)
                    VStack(spacing: 0) {
                        Rect().frame(width: 40, height: lines * 15)
                        Rect().frame(width: 40, height: 10).id("under")
                    }
                }
            }.frame(width: 80).id("row-1")
            Spacer()
        }.frame(width: 200, height: 100)
        """), motion = try motion()
        reshape(["lines": 2], in: view, motion)
        try check(["row-1": 0, "under": 30], in: view)
    }

    func testAChangeThatDoesNotMoveARowLeavesItsMotion() throws {
        let view = try view(), motion = try motion()
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
        pass(0.1)
        change(view, motion, LoomRowMotionPlan(fadeIn: [4])) { show([0, 1, 2, 3, 4], in: view) }
        XCTAssertEqual(try hosted(4, in: view).map(\.shownOpacity), [0, 0])
        try check(1, in: view, at: 5)
        pass(0.1)
        try check(1, in: view, at: 10)
        pass(0.3)
        try check(1, in: view, at: 20)
    }

    func testARowThatOnlyFadesKeepsItsSlideWithWhatItHosts() throws {
        let view = try view(), motion = try motion()
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
        pass(0.1)
        change(view, motion, LoomRowMotionPlan(fadeIn: [1])) {}
        XCTAssertEqual(try hosted(1, in: view).map(\.shownOpacity), [0, 0])
        try check(1, in: view, at: 5)
        pass(0.1)
        try check(1, in: view, at: 10)
    }

    func testARowThatIsAlreadyAtItsNewPlaceRestsWithWhatItHosts() throws {
        let view = try view(), motion = try motion()
        for head in [20, 10] {
            change(view, motion, LoomRowMotionPlan(slides: true)) {
                view.runtime.set("head", .int(head))
                view.updateNow()
            }
            pass(head == 20 ? 0.2 : 0)
            try check(1, in: view, at: 10)
        }
        pass(0.1)
        try check(1, in: view, at: 10)
        XCTAssertFalse(try hosted(1, in: view).contains(where: \.isSliding))
    }

    func testAHeldAnchorHoldsWhatItsRowsHost() throws {
        let view = try view(), motion = try motion()
        change(view, motion, LoomRowMotionPlan(slides: true, enterOffset: [0: -30], anchor: 2)) { show([0, 1, 2, 3], in: view) }
        for row in 1 ... 3 {
            try check(row, in: view, at: CGFloat(row) * 20)
            XCTAssertFalse(try hosted(row, in: view).contains(where: \.isSliding))
        }
        try check(0, in: view, at: -30)
    }

    func testAViewInARowThatGrowsGlidesFromItsOldPlaceButNotSideways() throws {
        let view = try view("""
        state head = 0
        state line = 10
        VStack(alignment: .leading, spacing: 0) {
            Rect().frame(width: 10, height: head)
            VStack(alignment: .leading, spacing: 0) {
                Rect().frame(width: 10, height: line)
                Media("view").frame(width: 20, height: 20).margin(leading: line)
            }.id("row-1")
            Spacer()
        }.frame(width: 200, height: 100)
        """), motion = try motion(), hosted = try hosted(1, in: view)[0]
        XCTAssertEqual(hosted.shownFrame.origin, CGPoint(x: 10, y: 10))
        change(view, motion, LoomRowMotionPlan(slides: true)) {
            view.runtime.set("head", .int(10))
            view.runtime.set("line", .int(30))
            view.updateNow()
        }
        for (passed, top) in [(0, 10), (0.2, 25), (0.3, 40)] as [(Double, CGFloat)] {
            pass(passed)
            XCTAssertEqual(hosted.shownFrame.minX, 30, accuracy: 0.01)
            XCTAssertEqual(hosted.shownFrame.minY, top, accuracy: 0.01)
        }
    }

    func testTheRowAndWhatItHostsTakeTheCurveOfThePolicy() throws {
        for curve in ["easeIn", "easeInOut", "default"] {
            let view = try view(), motion = try motion(curve)
            change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
            pass(0.1)
            try check(1, in: view, at: 20 * CGFloat(LoomTimingCurve(.named(curve)).value(at: 0.25)))
            view.releaseRowPins(motion.policy)
            XCTAssertEqual(try XCTUnwrap((view.surface as? Surface)?.pinTiming), .named(curve))
            view.removeFromSuperview()
        }
    }

    func testAScrollAroundTheChangeDoesNotPartARowAndWhatItHosts() throws {
        let view = try view(Self.scroll), motion = try motion(), list = try XCTUnwrap(view.element(id: "list"))
        view.scroll(list, toOffset: 10, animated: false)
        change(view, motion, LoomRowMotionPlan(slides: true)) {
            show([0, 1, 2, 3, 4, 5, 6, 7, 8], in: view)
            view.scroll(list, toOffset: 20, animated: false)
        }
        view.updateIfPending()
        try check(2, in: view, at: 10)
        pass(0.2)
        try check(2, in: view, at: 15)
        pass(0.3)
        try check(2, in: view, at: 20)
    }

    func testARowCutsWhatItHostsWhereTheRowIsShownAndTheListWhereItStays() throws {
        let view = try view(Self.scroll.replacingOccurrences(of: ".opacity(0.5)", with: ".cornerRadius(8).clip()")), motion = try motion()
        func check(_ cuts: [Int: [CGFloat]], line: UInt = #line) throws {
            for (row, cut) in cuts {
                let clips = try hosted(row, in: view)[1].shownClips, shown = try XCTUnwrap(clips.viewport, line: line)
                XCTAssertEqual(try XCTUnwrap(clips.rounded.first, line: line).rect.minY, cut[0], accuracy: 0.01, "\(row)", line: line)
                XCTAssertEqual(shown.minY, cut[0], accuracy: 0.01, "\(row)", line: line)
                XCTAssertEqual(shown.maxY, cut[1], accuracy: 0.01, "\(row)", line: line)
            }
        }
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3, 4, 5, 6, 7, 8], in: view) }
        try check([1: [0, 20], 5: [80, 100]])
        pass(0.2)
        try check([1: [10, 30], 5: [90, 100]])
        pass(0.3)
        try check([1: [20, 40]])
    }

    func testTheOwnMotionOfAViewIsNotAddedToTheMotionOfItsRow() throws {
        let view = try view(), motion = try motion(), native = try hosted(1, in: view)[0]
        native.pose = { (opacity: nil, offset: CGPoint(x: 0, y: 7), scale: CGSize(width: 1, height: 1)) }
        change(view, motion, LoomRowMotionPlan(slides: true)) { show([0, 1, 2, 3], in: view) }
        XCTAssertEqual(native.shownFrame.minY, 7, accuracy: 0.01)
        pass(0.5)
        XCTAssertEqual(native.shownFrame.minY, 27, accuracy: 0.01)
    }
}
#endif
