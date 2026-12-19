import AppKit
import LoomCore

extension LoomView {
    public static let scrollTimingFunction = CAMediaTimingFunction(controlPoints: 0.5, 1.0 + 0.4 / 3.0, 1.0, 1.0)

    public func scroll(_ e: Element, toOffset y: CGFloat, animated: Bool, duration: Double = 0.35, timingFunction explicitTiming: CAMediaTimingFunction? = nil, completion: ((Bool) -> Void)? = nil) {
        let maxY = max(0, e.contentSize.height - e.frame.height)
        let target = min(max(0, y), maxY)
        if !animated, e.overscrollY != 0, abs(target - min(max(0, e.scrollOffset.y), maxY)) <= 0.5 {
            completion?(true)
            return
        }
        releaseHeldPositionForNavigation(e)
        layerScroll?.reset(e)
        let old = e.scrollOffset.y
        func finish(after interval: Double) {
            guard let completion else { return }
            scheduleScrollCompletion(interval) { [weak e] in
                completion(e.map { abs($0.scrollOffset.y - target) <= 0.5 } ?? false)
            }
        }
        if animated, duration > 0, target == old, let flight = scrollFlight(of: e) {
            finish(after: flight.remaining)
            return
        }
        guard animated, duration > 0, let layer = e.renderObject as? ScrollLayer, target != old else {
            if (!animated || duration <= 0), let layer = e.renderObject as? ScrollLayer, layer.activeNavigation != nil {
                layer.cancelReveal()
                layer.dropResiduals()
            }
            moveScroll(e, by: target - old)
            completion?(true)
            return
        }
        let viewport = e.frame.height
        let presented = old + layer.residualOffsetY()
        let distance = abs(presented - target)
        let replacing = layer.activeNavigation != nil
        let origin = replacing ? presented : old
        var far = distance > viewport
        let settleMayNear = far && target >= maxY - 0.5 && distance <= 2 * viewport
        if replacing || (far && !settleMayNear) {
            layer.cancelReveal()
            layer.dropResiduals()
        }
        let farFrom = min(max(0, presented < target ? target - viewport : target + viewport), maxY)
        layer.extendTrail(far && !settleMayNear ? farFrom : origin, target, until: layer.localTime + duration + 0.05)
        let nearP0 = replacing ? -presented : layer.content.position.y
        navigateScroll(e, by: target - old)
        if settleMayNear {
            far = abs(presented - e.scrollOffset.y) > viewport
            if far {
                layer.cancelReveal()
                layer.dropResiduals()
                layer.extendTrail(farFrom, target, until: layer.localTime + duration + 0.05)
            }
        }
        installScrollFlight(layer, bottom: target >= maxY - 0.5, target: e.scrollOffset.y, from: far ? -farFrom : nearP0,
                            to: -target, duration: duration, timing: explicitTiming)
        finish(after: duration)
    }

    func installScrollFlight(_ layer: ScrollLayer, bottom: Bool, target: CGFloat, from: CGFloat, to: CGFloat,
                             duration: Double, timing: CAMediaTimingFunction?, deadline: CFTimeInterval? = nil) {
        let scale = max(1, layer.contentsScale)
        let displacement = ((from * scale).rounded() - (to * scale).rounded()) / scale
        let now = layer.localTime
        let remaining = deadline.map { $0 - now } ?? duration
        guard displacement != 0, remaining > 0 else { return }
        let a = timing == nil ? LoomLayerScrolling.scrollAnimation(duration: remaining) : CABasicAnimation(keyPath: "position")
        a.fromValue = NSValue(point: CGPoint(x: 0, y: displacement))
        a.toValue = NSValue(point: .zero)
        a.isAdditive = true
        a.beginTime = now
        a.duration = remaining
        if let timing { a.timingFunction = timing }
        if #available(macOS 12.0, *), let range = LoomFrameClock.fastRange(screenRate: Float(window?.screen?.maximumFramesPerSecond ?? 60), lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled) { a.preferredFrameRateRange = range }
        layer.installNavigation(a, bottom: bottom, target: target)
    }

    public func scrollFlight(of e: Element) -> (from: CGFloat, remaining: Double)? {
        guard let layer = e.renderObject as? ScrollLayer, let flight = layer.activeNavigation else { return nil }
        return (e.scrollOffset.y + layer.residualOffsetY(), max(0, flight.end - layer.localTime))
    }

    func catchNavigation(_ e: Element) {
        guard (e.renderObject as? ScrollLayer)?.activeNavigation != nil else { return }
        scrollByUser(e, by: 0)
    }

    func visibleOffsetY(_ e: Element) -> CGFloat {
        guard let layer = e.renderObject as? ScrollLayer, layer.activeNavigation != nil else { return e.scrollOffset.y }
        return e.scrollOffset.y + layer.residualOffsetY()
    }

    public func visualScrollOffset(of e: Element) -> CGPoint {
        guard let layer = e.renderObject as? ScrollLayer else { return e.scrollOffset }
        if layer.activeNavigation != nil {
            return CGPoint(x: e.scrollOffset.x, y: e.scrollOffset.y + layer.residualOffsetY())
        }
        let position = layer.content.presentation()?.position ?? layer.content.position
        return CGPoint(x: -position.x, y: -position.y)
    }

    public func scrollContentLayers(of e: Element) -> [CALayer] {
        guard let s = e.renderObject as? ScrollLayer else { return [] }
        return [s.content] + (s.mirror.map { [$0] } ?? [])
    }

    @discardableResult
    public func addScrollObserver(strips: Bool = false, _ observer: @escaping (Element) -> Void) -> Int {
        nextScrollObserver += 1
        var list: [(id: Int, strips: Bool, observer: (Element) -> Void)] = []
        swap(&list, &scrollObservers)
        list.append((nextScrollObserver, strips, observer))
        swap(&list, &scrollObservers)
        return nextScrollObserver
    }

    public func removeScrollObserver(_ id: Int) {
        var list: [(id: Int, strips: Bool, observer: (Element) -> Void)] = []
        swap(&list, &scrollObservers)
        list.removeAll { $0.id == id }
        swap(&list, &scrollObservers)
    }
}
