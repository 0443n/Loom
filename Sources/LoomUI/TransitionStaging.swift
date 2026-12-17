import AppKit
import LoomCore

extension Renderer {
    static func transitionOffset(_ kind: Substring) -> CGPoint? {
        guard let plus = kind.firstIndex(of: "+") else { return nil }
        var offset = CGPoint.zero
        var found = false
        for part in kind[kind.index(after: plus)...].split(separator: "+") {
            guard let axis = part.first, axis == "x" || axis == "y", let value = Double(part.dropFirst()), value.isFinite else { continue }
            let clamped = CGFloat(max(-100_000, min(100_000, value)))
            if axis == "x" { offset.x = clamped } else { offset.y = clamped }
            found = true
        }
        return found ? offset : nil
    }

    static func sinksBelowSiblings(_ kind: Substring) -> Bool {
        guard let plus = kind.firstIndex(of: "+") else { return false }
        return kind[kind.index(after: plus)...].split(separator: "+").contains("below")
    }

    static func idPrefix(_ id: String) -> String {
        guard let cut = id.lastIndex(where: { $0 == "_" || $0 == "-" }) else { return id }
        return String(id[..<cut])
    }

    func appearOffset(_ e: Element, _ l: LoomLayer, side: Substring, duration: Double, timing: CAMediaTimingFunction) {
        guard let offset = Renderer.transitionOffset(side), offset != .zero else { return }
        let spring = Renderer.sideCurve(side) == "spring"
        let move: CAAnimation
        if !spring, Renderer.timed(LoomBlur.transition(side).kind).duration == nil, let curve = e.style.animationCurve {
            move = curve.animation(keyPath: "position", from: NSValue(point: offset), to: NSValue(point: .zero), additive: true)
        } else {
            move = LoomSlide.position(from: offset, to: .zero, spring: spring, duration: duration, timing: timing)
        }
        l.add(move, forKey: "appearOffset")
    }

    func noteSinkingExit(_ l: LoomLayer, side: Substring, owner: Element) {
        guard Renderer.sinksBelowSiblings(side) else { return }
        pendingSinks.append((l, Renderer.idPrefix(owner.style.id)))
    }

    func sinkRetiringLayers() {
        let sinks = pendingSinks
        pendingSinks.removeAll()
        for (layer, prefix) in sinks {
            guard let host = layer.superlayer, let sublayers = host.sublayers else { continue }
            let lowest = sublayers.first { candidate in
                guard candidate !== layer, let live = candidate as? LoomLayer, let owner = live.owner else { return false }
                return prefix.isEmpty || owner.style.id.hasPrefix(prefix)
            }
            guard let lowest, let target = sublayers.firstIndex(where: { $0 === lowest }),
                  let current = sublayers.firstIndex(where: { $0 === layer }), current > target else { continue }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host.insertSublayer(layer, below: lowest)
            CATransaction.commit()
        }
    }
}
