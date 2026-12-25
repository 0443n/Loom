#if LOOM_PORTABLE
import Foundation
import LoomCore
import LoomCoreAnimation
import LoomNavigation

public final class LoomRowMotion {
    public typealias Policy = LoomRowMotionPolicy

    public let policy: Policy
    private var depth = 0
    private var captured: [AnyHashable: LoomRowCapture] = [:]
    private var ghosts: [AnyHashable: (drawn: AnyObject?, hosted: SimpleLayer?)] = [:]
    private var fading: [AnyHashable: SimpleLayer] = [:]
    private var pending = LoomRowMotionPlan()

    public init(policy: Policy) { self.policy = policy }

    public var isActive: Bool { depth > 0 }

    public func begin(view: LoomView?, removing: Set<AnyHashable> = [], reshaping: Set<AnyHashable> = [], rows: () -> [AnyHashable: Element]) {
        depth += 1
        guard depth == 1 else { return }
        forget()
        guard let view, view.window != nil else { return }
        LoomHostMotion.timeline.advance(to: LoomHostMotion.now())
        let rows = rows()
        captured = Dictionary(uniqueKeysWithValues: rows.map { id, row in (id, view.rowCapture(of: row, reshapes: reshaping.contains(id))) })
        for id in removing { ghosts[id] = rows[id].map { (view.surface.ghost(of: $0), view.hostedGhost(of: $0)) } }
    }

    public func end(_ motion: LoomRowMotionPlan, view: LoomView?, rows: () -> [AnyHashable: Element]) {
        pending.merge(motion)
        depth -= 1
        guard depth == 0 else { return }
        defer { forget() }
        guard let view, view.window != nil else { return }
        let motion = pending, rows = rows(), surface = view.surface
        surface.removeGhosts(Set(rows.keys))
        for id in rows.keys { fading.removeValue(forKey: id)?.removeFromSuperlayer() }
        guard !motion.isEmpty else { return }
        let targets = rows.mapValues(view.rect)
        let held = motion.anchor.flatMap { anchor in captured[anchor].flatMap { old in targets[anchor].map { old.frame.minY - $0.minY } } } ?? 0
        for (id, element) in rows {
            guard let target = targets[id]?.offsetBy(dx: 0, dy: held) else { continue }
            let previous = captured[id], step = policy.step(of: id, in: motion, captured: previous, target: target, hosted: false, down: 1), fades = step.entry.contains(.fades)
            guard step.start != nil || fades || step.clipsFrom != nil else { continue }
            let shift = step.start.map { $0.minY - target.minY }
            surface.moveRow(element, by: shift, fades: fades, from: step.clipsFrom, duration: policy.duration, curve: policy.preset)
            if step.holdsParts, let start = step.start, let previous {
                view.rowParts(shift: { _ in held }).hold(element, start: start.minY, end: target.minY, captured: previous.inner, movesItself: { $0.style.animation > 0 || surface.movesItself($0) }) { part, _, distance in
                    surface.moveRow(part, by: distance, fades: false, from: nil, duration: policy.duration, curve: policy.preset)
                }
            }
            for hosted in view.hostedViews(in: element) {
                let own = step.entry.nativeStart(of: hosted, in: previous).map { $0.minY - view.settledFrame(of: hosted).minY - held }
                hosted.ride(from: own ?? shift, fades: fades, along: policy)
            }
        }
        for id in motion.fadeOut where rows[id] == nil {
            guard let ghost = ghosts[id], let frame = captured[id]?.frame else { continue }
            if let drawn = ghost.drawn { surface.fade(drawn, as: id, in: frame, duration: policy.duration) }
            if let hosted = ghost.hosted { fade(hosted, as: id, over: view) }
        }
    }

    private func fade(_ ghost: SimpleLayer, as id: AnyHashable, over view: LoomView) {
        fading.updateValue(ghost, forKey: id)?.removeFromSuperlayer()
        view.layer?.addSublayer(ghost)
        ghost.animateAlpha(from: 1, to: 0, duration: policy.duration) { [weak self, weak ghost] _ in
            ghost?.removeFromSuperlayer()
            if let self, self.fading[id] === ghost { self.fading[id] = nil }
        }
    }

    private func forget() { (captured, ghosts, pending) = ([:], [:], LoomRowMotionPlan()) }
}

private extension LoomRowMotionPolicy {
    var preset: String { curveName == "easeInEaseOut" ? "easeInOut" : curveName }
    func timing(_ name: String) -> LoomAnimationTiming { LoomAnimationTiming(kind: .timing(name), duration: duration, delay: 0) }
}

private extension LoomView {
    func hostedViews(in row: Element) -> [LoomHostView] {
        LoomRowLayers.hosted(in: row, outside: [], parent: \.superview, layer: nativeView(for:)).filter { $0.superview === self }
    }

    func settledFrame(of hosted: LoomHostView) -> CGRect { element(mounting: hosted).map(rect) ?? hosted.frame }

    func hostedGhost(of row: Element) -> SimpleLayer? {
        let ghost = SimpleLayer()
        ghost.zPosition = 1
        for hosted in hostedViews(in: row) where !hosted.isHidden {
            guard let picture = hosted.picture(in: hosted.bounds) else { continue }
            let layer = SimpleLayer(frame: hosted.shownFrame)
            (layer.contents, layer.opacity) = (picture, Float(hosted.shownOpacity))
            (layer.cornerRadius, layer.maskedCorners, layer.masksToBounds) = (hosted.cornerRadius, hosted.maskedCorners, hosted.masksToBounds)
            ghost.addSublayer(layer)
        }
        return ghost.sublayers == nil ? nil : ghost
    }

    func rowParts(through opens: @escaping (Element) -> Bool = { _ in true }, shift: @escaping (Element) -> CGFloat) -> LoomRowInnerMotion<Element> {
        LoomRowInnerMotion(children: { element in
            guard opens(element) else { return [] }
            return element.kind == .fits ? element.chosenAlternative.map { [$0] } ?? [] : element.layoutChildren
        }, top: { self.rect(of: $0).minY + shift($0) })
    }

    func rowCapture(of row: Element, reshapes: Bool) -> LoomRowCapture {
        let shown = surface.shownFrame(of: row)
        var inner: [ObjectIdentifier: CGFloat] = [:]
        rowParts(through: { reshapes || !$0.needsLayer }, shift: surface.rowShift).capture(row, into: &inner)
        let natives = hostedViews(in: row).map { (ObjectIdentifier($0), settledFrame(of: $0).offsetBy(dx: 0, dy: $0.slid?.y ?? 0)) }
        return LoomRowCapture(frame: shown.frame, wasClipping: shown.isClipped, drawnFrames: [:], nativeFrames: Dictionary(uniqueKeysWithValues: natives), inner: inner)
    }
}

public extension LoomView {
    func pinRows(to source: LoomView?) { surface.pinRows(of: source?.surface) }
    func holdRowPins() { surface.holdRowPins() }
    func releaseRowPins(_ policy: LoomRowMotionPolicy?) { surface.releaseRowPins(duration: policy?.duration ?? 0, timing: .named(policy?.preset ?? "easeOut")) }

    func slideViewport(by offset: CGFloat, duration: Double, timing: LoomTiming) {
        guard offset != 0 else { return }
        viewportSlide = (LoomHostMotion.now() + duration, timing)
        ([self] + viewportFollowers.live).forEach { $0.slideOn(by: offset, duration, timing) }
    }

    func followViewportSlides(_ follower: LoomHostView) {
        viewportFollowers.insert(follower)
        guard let slide = viewportSlide, slide.end > LoomHostMotion.now() else { return }
        follower.slideOn(by: shownFrame.minY - frame.minY, slide.end - LoomHostMotion.now(), slide.timing)
    }

    func stopFollowingViewportSlides(_ follower: LoomHostView) { viewportFollowers.remove(follower) }
}

private extension LoomHostView {
    func ride(from offset: CGFloat?, fades: Bool, along policy: LoomRowMotionPolicy) {
        if let offset {
            let side = slid?.x ?? 0
            stopSliding()
            if side != 0 || abs(offset) > 0.25 { slide(from: CGPoint(x: side, y: offset), policy.timing(policy.preset), completion: nil) }
        }
        if fades { fade(from: 0, to: Double(alphaValue), policy.timing("easeOut"), completion: nil) }
    }

    func slideOn(by offset: CGFloat, _ duration: Double, _ timing: LoomTiming) {
        let kind: LoomAnimationTiming.Kind
        switch timing {
        case let .named(name): kind = .timing(name)
        case let .bezier(a, b, c, d): kind = .bezier(a, b, c, d)
        }
        slide(from: CGPoint(x: 0, y: shownFrame.minY - frame.minY + offset), LoomAnimationTiming(kind: kind, duration: duration, delay: 0), completion: nil)
    }
}
#endif
