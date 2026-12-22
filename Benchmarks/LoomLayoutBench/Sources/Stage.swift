import AppKit
import LoomCompiler
import LoomCore
@_spi(LoomBench) @_spi(LoomTools) import LoomUI

public enum LayoutBenchError: Error, CustomStringConvertible {
    case missingScenario(String)
    case unavailable(String)

    public var description: String {
        switch self {
        case let .missingScenario(name): return "no scenario named \(name)"
        case let .unavailable(reason): return reason
        }
    }
}

public final class Stage {
    public static let framesPerSecond = 120
    public static let period = 1 / Double(framesPerSecond)

    let view: LoomView
    let window: NSWindow
    var data: SeededData
    private(set) var now: CFTimeInterval
    private let driver: LoomBenchDriver
    private let images = HostImages()
    private let stickers = StickerPlayer()
    private var pointer = CGPoint.zero

    init(document: Document, scenario: Scenario, start: CFTimeInterval) {
        data = SeededData(seed: scenario.seed)
        now = start
        let bounds = CGRect(origin: .zero, size: scenario.size)
        let stickers = stickers
        view = LoomView(document: document, theme: .light, initialState: scenario.state(&data), frame: bounds, images: images,
                        layers: { stickers.layer(for: $0) }, trust: .app, rendersInitially: false)
        stickers.attach(to: view)
        images.stickers = stickers
        window = NSWindow(contentRect: bounds.offsetBy(dx: -12000, dy: -12000), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        WindowColorSpace.apply(to: window)
        window.contentView = view
        driver = LoomBenchDriver(view: view, framesPerSecond: Self.framesPerSecond, from: start)
        window.orderFrontRegardless()
        view.setGlideReplayClock { [weak self] in self?.now ?? start }
        view.updateNow()
        CATransaction.flush()
    }

    func close() {
        view.setGlideReplayClock(nil)
        window.contentView = nil
        window.close()
        CATransaction.flush()
    }

    func advance(to time: CFTimeInterval) {
        now = time
        driver.advance(to: time)
        view.updateNow()
    }

    var playsAtRest: Bool {
        func animates(_ layer: CALayer) -> Bool {
            layer.animationKeys()?.contains { (layer.animation(forKey: $0)?.repeatCount ?? 0) > 0 } == true || layer.sublayers?.contains(where: animates) == true
        }
        return stickers.isPlaying || view.layer.map(animates) == true
    }

    var loadsImages: Bool { images.pending > 0 }

    func moveClock(to time: CFTimeInterval) { now = time }

    func presentMirror() -> LoomBenchMirrorPass? { driver.presentMirror(at: now) }

    func set(_ slot: String, _ value: Value, animation: Double = 0) {
        if animation > 0 { view.runtime.set(slot, value, animation: animation) } else { view.runtime.set(slot, value) }
    }

    func apply(_ slot: String, _ operations: [LoomListOp], animation: Double = 0) {
        if animation > 0 { view.runtime.animateNextFlush(animation) }
        _ = view.runtime.applyListOps(slot, operations)
    }

    func count(_ slot: String) -> Int {
        view.runtime.value(of: slot)?.asList?.count ?? 0
    }

    func wheel(_ dy: Double, dx: Double = 0, phase: Int64, at point: CGPoint) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.timestamp = CGEventTimestamp(now * 1e9)
        guard let wheel = NSEvent(cgEvent: event) else { return }
        view.scrollWheel(with: wheel, at: point)
    }

    func fling(_ frame: Int, every cycle: Int = 60, speed: Double = 150, pattern: [Double] = [1, 1, -1, 1], horizontal: Bool = false, at point: CGPoint) {
        let step = frame % cycle
        guard step <= 10 else { return }
        let delta = pattern[frame / cycle % pattern.count] * speed * min(1, Double(step + 1) / 4)
        let phase: Int64 = step == 0 ? 1 : step == 10 ? 4 : 2
        let moved = step == 10 ? 0 : delta
        wheel(horizontal ? 0 : moved, dx: horizontal ? moved : 0, phase: phase, at: point)
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: now, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .mouseMoved ? 0 : 1)
    }

    func hover(at point: CGPoint) { mouse(.mouseMoved, point).map { view.mouseMoved(with: $0) } }

    func press(at point: CGPoint) { mouse(.leftMouseDown, point).map { view.mouseDown(with: $0) } }

    func drag(to point: CGPoint) { mouse(.leftMouseDragged, point).map { view.mouseDragged(with: $0) } }

    func release(at point: CGPoint) { mouse(.leftMouseUp, point).map { view.mouseUp(with: $0) } }

    func resize(to size: CGSize) {
        window.setContentSize(size)
        view.setFrameSize(size)
    }

    func switchTheme(dark: Bool) {
        LoomView.replaceAppearance { view.replaceTheme(dark ? .dark : .light) }
    }
}
