import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class FlightTests: XCTestCase {
    var windows: [NSWindow] = []

    override func setUp() {
        LoomFlights.reduceMotion = { false }
    }

    override func tearDown() {
        for window in windows {
            for record in LoomFlights.pending where record.window === window { LoomFlights.drop(record, animated: false) }
            for landing in LoomFlights.landings where landing.record.window === window { LoomFlights.land(landing) }
            window.contentView = nil
            window.close()
        }
        windows = []
        LoomFlights.reduceMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    }

    private func view(_ source: String, frame: NSRect, in content: NSView) throws -> LoomView {
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: doc, frame: frame)
        content.addSubview(view)
        view.updateNow()
        return view
    }

    private func makeWindow() -> NSView {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        window.contentView = content
        windows.append(window)
        return content
    }

    private let composer = """
    ZStack(alignment: .topLeading) {
        Rect().fill(.accent).cornerRadius(12).frame(width: 200, height: 40).margin(leading: 20, top: 10).flightSource("send").id("field")
    }.frame(width: 400, height: 60)
    """

    private let history = """
    state rows = [1]
    state got = []
    VStack(alignment: .leading, spacing: 10) {
        for k in rows key k {
            Rect().fill(.card).frame(width: 120 + k * 10, height: 30).margin(leading: 200)
                .flightTarget("send", hold: 0.2)
                .onFlight { got = got + [mergeRecord(landing, ["k": k])] }
                .id("row\\(k)")
        }
    }.frame(width: 400, height: 300, alignment: .topLeading)
    """

    private func landings(_ view: LoomView) -> [LoomRecord] {
        guard case let .list(items)? = view.runtime.value(of: "got") else { return [] }
        return items.compactMap { if case let .record(r) = $0 { return r } else { return nil } }
    }

    func testNewTargetInAnotherDocumentCatchesTheFlightWithSourceGeometry() throws {
        let content = makeWindow()
        let list = try view(history, frame: NSRect(x: 0, y: 100, width: 400, height: 300), in: content)
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)

        XCTAssertTrue(input.launchFlight("send", anchors: ["text": CGPoint(x: 30, y: 35)]))
        XCTAssertTrue(LoomFlights.isPending("send", in: content.window))

        list.updateNow()
        XCTAssertTrue(landings(list).isEmpty, "a target present at launch is not a new arrival")

        list.runtime.set("rows", .list([.int(1), .int(2)]))
        list.updateNow()

        let got = landings(list)
        XCTAssertEqual(got.count, 1)
        let landing = try XCTUnwrap(got.first)
        XCTAssertEqual(landing["k"]?.asInt, 2)
        let row = try XCTUnwrap(list.element(id: "row2"))
        let rowFrame = list.layoutFrame(of: row)
        let sourceInList = list.convert(input.convert(CGRect(x: 20, y: 10, width: 200, height: 40), to: nil), from: nil)
        XCTAssertEqual(landing["x"]?.asDouble ?? .nan, Double(sourceInList.minX - rowFrame.minX), accuracy: 0.01)
        XCTAssertEqual(landing["y"]?.asDouble ?? .nan, Double(sourceInList.minY - rowFrame.minY), accuracy: 0.01)
        XCTAssertEqual(landing["w"]?.asDouble, 200)
        XCTAssertEqual(landing["h"]?.asDouble, 40)
        XCTAssertEqual(landing["r"]?.asDouble, 12)
        XCTAssertEqual(landing["tw"]?.asDouble, Double(rowFrame.width))
        XCTAssertEqual(landing["count"]?.asInt, 1)
        XCTAssertNotNil(landing["since"]?.asDouble)
        let ghost = try XCTUnwrap(landing["ghost"]?.asString)
        XCTAssertNotNil(LoomFlights.ghost(named: ghost))
        if case let .record(anchors)? = landing["anchors"], case let .record(text)? = anchors["text"] {
            XCTAssertEqual(text["x"]?.asDouble ?? .nan, Double(30 + input.frame.minX - list.frame.minX) - Double(rowFrame.minX), accuracy: 0.01)
        } else {
            XCTFail("anchors")
        }

        XCTAssertFalse(LoomFlights.isPending("send", in: content.window))
        XCTAssertTrue(LoomFlights.isLanding("send", in: content.window))
        XCTAssertTrue(list.renderer.presentations[ObjectIdentifier(row)]?.element === row, "the target is lifted above the documents")

        let landed = expectation(description: "hand-off")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { landed.fulfill() }
        wait(for: [landed], timeout: 2)
        XCTAssertFalse(LoomFlights.isActive("send", in: content.window))
        XCTAssertTrue(list.renderer.presentations.isEmpty, "the target goes back to its document")
        XCTAssertNil(LoomFlights.ghost(named: ghost))
    }

    func testAllNewTargetsOfOneUpdateShareTheFlight() throws {
        let content = makeWindow()
        let list = try view(history, frame: NSRect(x: 0, y: 100, width: 400, height: 300), in: content)
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)
        XCTAssertTrue(input.launchFlight("send"))
        list.runtime.set("rows", .list([.int(1), .int(2), .int(3)]))
        list.updateNow()
        let got = landings(list)
        XCTAssertEqual(got.map { $0["k"]?.asInt }, [2, 3])
        XCTAssertEqual(got.map { $0["count"]?.asInt }, [2, 2])
        XCTAssertEqual(got.map { $0["index"]?.asInt }, [0, 1])
        let first = try XCTUnwrap(got.first)
        if case let .record(union)? = first["union"] {
            XCTAssertEqual(union["h"]?.asDouble, 70)
            XCTAssertEqual(union["y"]?.asDouble, 0)
        } else {
            XCTFail("union")
        }
    }

    func testUncaughtFlightDropsAfterTheTimeout() throws {
        let content = makeWindow()
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)
        XCTAssertTrue(input.launchFlight("send", parks: true, timeout: 0.1))
        XCTAssertEqual(LoomFlights.overlays[ObjectIdentifier(content.window!)]?.layer?.sublayers?.count, 1, "the snapshot waits at the source")
        let dropped = expectation(description: "drop")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { dropped.fulfill() }
        wait(for: [dropped], timeout: 2)
        XCTAssertFalse(LoomFlights.isPending("send", in: content.window))
    }

    func testCancelAndReduceMotion() throws {
        let content = makeWindow()
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)
        XCTAssertTrue(input.launchFlight("send"))
        LoomFlights.cancel("send", in: content.window, animated: false)
        XCTAssertFalse(LoomFlights.isActive("send", in: content.window))
        LoomFlights.reduceMotion = { true }
        XCTAssertFalse(input.launchFlight("send"))
        XCTAssertFalse(input.launchFlight("missing"))
    }

    func testGhostImageNameDrawsTheSnapshot() throws {
        let content = makeWindow()
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)
        XCTAssertTrue(input.launchFlight("send"))
        let name = try XCTUnwrap(LoomFlights.pending.first?.ghost)
        let ghost = try view("""
        Image("\(name)").contentMode("stretch").frame(width: 100, height: 20).id("ghost")
        """, frame: NSRect(x: 0, y: 200, width: 100, height: 20), in: content)
        let layer = try XCTUnwrap(ghost.element(id: "ghost")?.renderObject as? CALayer)
        XCTAssertNotNil(layer.contents)
    }

    func testOnFlightOfAnAncestorRunsForATargetInside() throws {
        let content = makeWindow()
        let list = try view("""
        state rows = [1]
        state got = []
        VStack(alignment: .leading) {
            for k in rows key k {
                HStack {
                    Rect().frame(width: 20, height: 20).flightTarget("send").id("button\\(k)")
                    Text("row")
                }.onFlight { got = got + [mergeRecord(landing, ["k": k])] }
            }
        }.frame(width: 400, height: 300, alignment: .topLeading)
        """, frame: NSRect(x: 0, y: 100, width: 400, height: 300), in: content)
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)
        XCTAssertTrue(input.launchFlight("send"))
        list.runtime.set("rows", .list([.int(1), .int(2)]))
        list.updateNow()
        XCTAssertEqual(landings(list).map { $0["k"]?.asInt }, [2])
        XCTAssertEqual(landings(list).first?["tw"]?.asDouble, 20)
        let button = try XCTUnwrap(list.element(id: "button2"))
        XCTAssertTrue(list.renderer.presentations[ObjectIdentifier(button)]?.element === button)
    }

    func testCompilerAcceptsTheModifiers() throws {
        XCTAssertNoThrow(try LoomCompiler.compile("""
        state seen = nil
        Rect().flightTarget("a").onFlight { seen = landing.x }
        """))
        XCTAssertThrowsError(try LoomCompiler.compile("""
        Rect().flightTarget(id: "a", speed: 2)
        """))
    }

    func testContentRectNarrowsTheLandingAndTheUnion() throws {
        let content = makeWindow()
        let list = try view("""
        state rows = [1]
        state got = []
        VStack(alignment: .leading, spacing: 10) {
            for k in rows key k {
                Rect().fill(.card).frame(width: 300, height: 40)
                    .flightTarget("send", hold: 0.2, content: [100, 4, 120, 30], standIn: false)
                    .onFlight { got = got + [mergeRecord(landing, ["k": k])] }
            }
        }.frame(width: 400, height: 300, alignment: .topLeading)
        """, frame: NSRect(x: 0, y: 100, width: 400, height: 300), in: content)
        let input = try view(composer, frame: NSRect(x: 0, y: 0, width: 400, height: 60), in: content)
        XCTAssertTrue(input.launchFlight("send"))
        list.runtime.set("rows", .list([.int(1), .int(2), .int(3)]))
        list.updateNow()
        let got = landings(list)
        XCTAssertEqual(got.map { $0["k"]?.asInt }, [2, 3])
        guard case let .record(own)? = got.first?["content"], case let .record(union)? = got.first?["union"] else { return XCTFail("content") }
        XCTAssertEqual(own["x"]?.asDouble, 100)
        XCTAssertEqual(own["w"]?.asDouble, 120)
        XCTAssertEqual(union["y"]?.asDouble, 4)
        XCTAssertEqual(union["h"]?.asDouble, 80)
    }

    func testShrinkDropMatchesTheOldSpring() throws {
        let drop = LoomFlightDrop.shrink(to: 0.1, duration: 0.3, fadeDuration: 0.18)
        let animations = LoomFlights.dropAnimations(drop)
        XCTAssertEqual(animations.count, 2)
        let fade = try XCTUnwrap(animations.first as? CASpringAnimation)
        XCTAssertEqual(fade.keyPath, "opacity")
        XCTAssertEqual(fade.stiffness, 1000)
        XCTAssertEqual(Double(fade.speed), 0.5 / 0.18, accuracy: 1e-4)
        let scale = try XCTUnwrap(animations.last as? CASpringAnimation)
        XCTAssertEqual(scale.toValue as? CGFloat, 0.1)
        XCTAssertEqual(Double(scale.speed), 0.5 / 0.3, accuracy: 1e-4)
        XCTAssertEqual(LoomFlights.dropAnimations(.fade).count, 1)
    }

    func testEaseSamplesCoreAnimationCurves() {
        XCTAssertEqual(LoomTimingCurve(.named("linear")).value(at: 0.3), 0.3, accuracy: 1e-6)
        XCTAssertEqual(LoomTimingCurve(.named("easeInOut")).value(at: 0.5), 0.5, accuracy: 1e-6)
        XCTAssertEqual(LoomTimingCurve(.named("easeInOut")).value(at: 0.25), 0.129, accuracy: 0.002)
        XCTAssertEqual(LoomTimingCurve(.bezier(0.23, 1, 0.32, 1)).value(at: 1), 1)
    }

}
