import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

private final class FlippedHost: NSView {
    override var isFlipped: Bool { true }
}

private final class SharedViewControl: LoomNativeControl {
    let view: NSView
    init(_ view: NSView) { self.view = view }
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
}

private final class PlaybackNative: LoomNativePlaybackControl {
    let view = NSView()
    let playsInBackgroundWindow: Bool
    var playable: [Bool] = []
    init(background: Bool) { playsInBackgroundWindow = background }
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
    func setPlayable(_ playable: Bool) { self.playable.append(playable) }
}

private final class PlaybackLayer: LoomHostedLayer {
    let layer = CALayer()
    let playsInBackgroundWindow: Bool
    var playable: [Bool] = []
    init(background: Bool) { playsInBackgroundWindow = background }
    func update(_ element: Element, size: CGSize, scale: CGFloat, space: CGColorSpace, theme: LoomTheme) {}
    var playsMedia: Bool { true }
    func setPlayable(_ playable: Bool) { self.playable.append(playable) }
}

private final class PolicyNative: LoomNativeControl {
    let view = NSView()
    let inner = NSView(frame: CGRect(x: 10, y: 10, width: 10, height: 10))
    var hitPolicy: LoomNativeHitPolicy
    init(_ policy: LoomNativeHitPolicy) {
        hitPolicy = policy
        view.addSubview(inner)
    }
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
}

final class NativeHostingTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.contentView = nil; $0.close() }
        windows = []
        super.tearDown()
    }

    private func host(_ source: String, size: NSSize = NSSize(width: 300, height: 200), style: NSWindow.StyleMask = [.borderless], configure: (LoomView) -> Void) throws -> (LoomView, FlippedHost) {
        let container = FlippedHost(frame: NSRect(origin: .zero, size: size))
        let view = LoomView(document: try Document(data: LoomCompiler.compile(source).encoded()), frame: container.bounds, trust: .app)
        configure(view)
        container.addSubview(view)
        let window = NSWindow(contentRect: container.frame, styleMask: style, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = container
        windows.append(window)
        view.updateNow()
        CATransaction.flush()
        return (view, container)
    }

    func testASharedNativeViewHandedToANewElementInOnePassStaysAttachedAtTheNewFrame() throws {
        let shared = NSView()
        var made = 0
        let (view, _) = try host("""
        state a = true
        ZStack(alignment: .topLeading) {
            if a {
                Media("v").frame(width: 40, height: 40).margin(leading: 10, top: 10).transition("fade/0.3/easeOut|fade/0.3/easeOut").id("a")
            } else {
                Media("v").frame(width: 80, height: 60).margin(leading: 100, top: 20).transition("fade/0.3/easeOut|fade/0.3/easeOut").id("b")
            }
        }.frame(width: 300, height: 200)
        """) { view in
            view.media = { _, _ in
                made += 1
                return SharedViewControl(shared)
            }
        }
        XCTAssertTrue(shared.superview === view)
        XCTAssertEqual(shared.frame, CGRect(x: 10, y: 10, width: 40, height: 40))
        view.runtime.set("a", .bool(false))
        view.updateNow()
        CATransaction.flush()
        XCTAssertEqual(made, 2)
        XCTAssertTrue(shared.superview === view)
        XCTAssertEqual(shared.frame, CGRect(x: 100, y: 20, width: 80, height: 60))
        XCTAssertNil(shared.layer?.animation(forKey: "loom.exit"))
        XCTAssertTrue((shared.layer?.animationKeys() ?? []).allSatisfy { !$0.contains("exit") && !$0.contains("leave") }, "\(shared.layer?.animationKeys() ?? [])")
        view.runtime.set("a", .bool(true))
        view.updateNow()
        CATransaction.flush()
        XCTAssertTrue(shared.superview === view)
        XCTAssertEqual(shared.frame, CGRect(x: 10, y: 10, width: 40, height: 40))
    }

    func testOptedInPlaybackKeepsPlayingInAVisibleWindowThatIsNotKey() throws {
        LoomFrameClock.assumeVisible = true
        defer { LoomFrameClock.assumeVisible = false }
        var natives: [String: PlaybackNative] = [:]
        var layers: [String: PlaybackLayer] = [:]
        let (view, _) = try host("""
        HStack(spacing: 0) {
            Media("native:bg").frame(width: 40, height: 40)
            Media("native:fg").frame(width: 40, height: 40)
            Media("layer:bg").frame(width: 40, height: 40)
            Media("layer:fg").frame(width: 40, height: 40)
            Text("Ab").font(size: 12)
        }.frame(width: 300, height: 200)
        """, style: [.titled]) { view in
            view.media = { e, _ in
                guard e.style.image.hasPrefix("native:") else { return nil }
                let n = PlaybackNative(background: e.style.image.hasSuffix("bg"))
                natives[e.style.image] = n
                return n
            }
            view.hostedLayers = { e in
                guard e.style.image.hasPrefix("layer:") else { return nil }
                let l = PlaybackLayer(background: e.style.image.hasSuffix("bg"))
                layers[e.style.image] = l
                return l
            }
        }
        let window = try XCTUnwrap(view.window)
        XCTAssertFalse(window.isKeyWindow)
        XCTAssertTrue(window.canBecomeKey)
        view.refreshInlinePlayback()
        XCTAssertEqual(natives["native:bg"]?.playable.last, true)
        XCTAssertNotEqual(natives["native:fg"]?.playable.last, true)
        XCTAssertEqual(layers["layer:bg"]?.playable.last, true)
        XCTAssertNotEqual(layers["layer:fg"]?.playable.last, true)
        LoomFrameClock.assumeVisible = false
        view.refreshInlinePlayback()
        if !window.occlusionState.contains(.visible) {
            XCTAssertEqual(natives["native:bg"]?.playable.last, false)
            XCTAssertEqual(layers["layer:bg"]?.playable.last, false)
        }
    }

    private func hit(_ container: NSView, _ p: CGPoint) -> NSView? {
        container.hitTest(container.convert(p, to: container.superview))
    }

    private func mouse(_ type: NSEvent.EventType, _ view: LoomView, _ p: CGPoint) throws -> NSEvent {
        let window = try XCTUnwrap(view.window)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseUp || type == .mouseMoved ? 0 : 1))
    }

    func testHitThroughAndHitPoliciesLetClicksAndHoverReachTheDocumentUnderAHostedNative() throws {
        var controls: [String: PolicyNative] = [:]
        let (view, container) = try host("""
        state taps = 0
        state over = 0
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Media("through").frame(width: 40, height: 40).hitThrough()
            }.frame(width: 40, height: 40).margin(leading: 10, top: 10).onTap { taps += 1 }.onHover { over = hovering ? 1 : 0 }
            Media("none").frame(width: 40, height: 40).margin(leading: 60, top: 10)
            Media("subviews").frame(width: 40, height: 40).margin(leading: 110, top: 10)
            Media("view").frame(width: 40, height: 40).margin(leading: 160, top: 10)
            Media("under").frame(width: 40, height: 40).margin(leading: 210, top: 10)
            Media("over").frame(width: 40, height: 40).margin(leading: 210, top: 10)
        }.frame(width: 300, height: 200)
        """) { view in
            view.media = { e, _ in
                let name = e.style.image
                let policy: LoomNativeHitPolicy = name == "none" || name == "over" ? .none : name == "subviews" ? .subviews : .view
                let control = PolicyNative(policy)
                controls[name] = control
                return control
            }
        }
        let through = try XCTUnwrap(controls["through"])
        XCTAssertTrue(through.view.superview != nil)
        XCTAssertIdentical(hit(container, CGPoint(x: 15, y: 15)), view)
        XCTAssertIdentical(hit(container, CGPoint(x: 25, y: 25)), view)
        XCTAssertIdentical(hit(container, CGPoint(x: 65, y: 15)), view)
        XCTAssertIdentical(hit(container, CGPoint(x: 115, y: 15)), view)
        XCTAssertIdentical(hit(container, CGPoint(x: 125, y: 35)), controls["subviews"]?.inner)
        XCTAssertIdentical(hit(container, CGPoint(x: 165, y: 15)), controls["view"]?.view)
        XCTAssertIdentical(hit(container, CGPoint(x: 175, y: 35)), controls["view"]?.inner)
        var pair = [try XCTUnwrap(controls["over"]), try XCTUnwrap(controls["under"])]
        pair.sort { view.subviews.firstIndex(of: $0.view)! > view.subviews.firstIndex(of: $1.view)! }
        pair[0].hitPolicy = .none
        pair[1].hitPolicy = .view
        XCTAssertIdentical(hit(container, CGPoint(x: 215, y: 15)), pair[1].view)
        view.mouseDown(with: try mouse(.leftMouseDown, view, CGPoint(x: 25, y: 25)))
        view.mouseUp(with: try mouse(.leftMouseUp, view, CGPoint(x: 25, y: 25)))
        XCTAssertEqual(view.runtime.value(of: "taps")?.asInt, 1)
        view.mouseMoved(with: try mouse(.mouseMoved, view, CGPoint(x: 25, y: 25)))
        XCTAssertEqual(view.runtime.value(of: "over")?.asInt, 1)
        view.mouseMoved(with: try mouse(.mouseMoved, view, CGPoint(x: 280, y: 180)))
        XCTAssertEqual(view.runtime.value(of: "over")?.asInt, 0)
    }

    func testAHitThroughNativeInsideAScrolledMediaContainerPassesClicksToTheDocument() throws {
        var made: [PolicyNative] = []
        let (view, container) = try host("""
        ScrollView {
            VStack(spacing: 0) {
                Media("row").frame(width: 40, height: 40).hitThrough().margin(leading: 10, top: 10)
                Media("row").frame(width: 40, height: 40).margin(leading: 10, top: 10)
                Rect().frame(width: 10, height: 600)
            }
        }.fillWidth().fillHeight()
        """) { view in
            view.mediaFollowsScroll = true
            view.hostedViewsFollowScroll = true
            view.media = { _, _ in
                let control = PolicyNative(.view)
                made.append(control)
                return control
            }
        }
        XCTAssertEqual(made.count, 2)
        XCTAssertTrue(made[0].view.superview is LoomMediaScrollContainer.Document)
        XCTAssertIdentical(hit(container, CGPoint(x: 15, y: 15)), view)
        XCTAssertIdentical(hit(container, CGPoint(x: 15, y: 65)), made[1].view)
    }
}
