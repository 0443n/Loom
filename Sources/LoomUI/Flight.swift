import AppKit
import LoomCore

public struct LoomFlightLaunch {
    public var id: String
    public var frame: CGRect
    public var cornerRadius: CGFloat
    public var snapshot: CGImage?
    public var snapshotFrame: CGRect?
    public var anchors: [String: CGPoint]
    public var parks: Bool
    public var timeout: Double
    public var dropScale: CGFloat
    public weak var conceals: CALayer?

    public init(id: String, frame: CGRect, cornerRadius: CGFloat = 0, snapshot: CGImage? = nil, snapshotFrame: CGRect? = nil,
                anchors: [String: CGPoint] = [:], parks: Bool = false, timeout: Double = 1, dropScale: CGFloat = 1, conceals: CALayer? = nil) {
        self.id = id
        self.frame = frame
        self.cornerRadius = cornerRadius
        self.snapshot = snapshot
        self.snapshotFrame = snapshotFrame
        self.anchors = anchors
        self.parks = parks
        self.timeout = timeout
        self.dropScale = dropScale
        self.conceals = conceals
    }
}

final class LoomFlightRecord {
    let serial: Int
    let launch: LoomFlightLaunch
    weak var window: NSWindow?
    var known: [LoomFlightWeakElement]
    var parked: CALayer?
    var caught = false
    var landings = 0
    let launchedAt: CFTimeInterval

    init(serial: Int, launch: LoomFlightLaunch, window: NSWindow, known: [LoomFlightWeakElement]) {
        self.serial = serial
        self.launch = launch
        self.window = window
        self.known = known
        self.launchedAt = CACurrentMediaTime()
    }

    var ghost: String { LoomFlights.ghostPrefix + String(serial) }

    func isKnown(_ element: Element) -> Bool {
        known.contains { $0.element === element }
    }
}

struct LoomFlightWeakElement {
    weak var element: Element?
}

final class LoomFlightLanding {
    let record: LoomFlightRecord
    weak var view: LoomView?
    weak var element: Element?
    let host: LoomPresentationHost
    let until: CFTimeInterval

    init(record: LoomFlightRecord, view: LoomView, element: Element, host: LoomPresentationHost, until: CFTimeInterval) {
        self.record = record
        self.view = view
        self.element = element
        self.host = host
        self.until = until
    }
}

public enum LoomFlights {
    public static let ghostPrefix = "loom.flight:"
    public static let didChangeNotification = Notification.Name("LoomFlightsDidChange")
    public static var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var pending: [LoomFlightRecord] = []
    static var landings: [LoomFlightLanding] = []
    static var overlays: [ObjectIdentifier: LoomPresentationHost] = [:]
    static var serial = 0
    static let dropDuration = 0.15
    static let dropKey = "loom.flight.drop"
    static let concealKey = "loom.flight.conceal"

    public static func isActive(_ id: String, in window: NSWindow?) -> Bool {
        pending.contains { $0.launch.id == id && $0.window === window } || landings.contains { $0.record.launch.id == id && $0.record.window === window }
    }

    public static func isPending(_ id: String, in window: NSWindow?) -> Bool {
        pending.contains { $0.launch.id == id && $0.window === window }
    }

    public static func isLanding(_ id: String, in window: NSWindow?) -> Bool {
        landings.contains { $0.record.launch.id == id && $0.record.window === window }
    }

    static func ghost(named name: String) -> CGImage? {
        guard name.hasPrefix(ghostPrefix), let serial = Int(name.dropFirst(ghostPrefix.count)) else { return nil }
        return pending.first { $0.serial == serial }?.launch.snapshot ?? landings.first { $0.record.serial == serial }?.record.launch.snapshot
    }

    @discardableResult
    public static func launch(_ launch: LoomFlightLaunch, in window: NSWindow) -> Bool {
        cancel(launch.id, in: window, animated: false)
        guard !reduceMotion(), launch.frame.width > 0, launch.frame.height > 0 else { return false }
        var known: [LoomFlightWeakElement] = []
        if let content = window.contentView {
            for view in loomViews(in: content) where view.runtime.document.hasFlightTargets {
                view.runtime.root?.forEachDescendant { e in
                    if targetId(e.style.flightTarget) == launch.id { known.append(LoomFlightWeakElement(element: e)) }
                }
            }
        }
        serial &+= 1
        let record = LoomFlightRecord(serial: serial, launch: launch, window: window, known: known)
        pending.append(record)
        if launch.parks, let snapshot = launch.snapshot, let overlay = overlay(in: window), let layer = overlay.layer {
            let parked = CALayer()
            parked.contents = snapshot
            parked.contentsGravity = .resize
            parked.cornerRadius = launch.cornerRadius
            parked.masksToBounds = launch.cornerRadius > 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            parked.frame = overlay.convert(launch.snapshotFrame ?? launch.frame, from: nil)
            layer.addSublayer(parked)
            CATransaction.commit()
            record.parked = parked
        }
        if let source = launch.conceals { conceal(source) }
        changed()
        let expected = record.serial
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, launch.timeout)) {
            guard let current = pending.first(where: { $0.serial == expected }) else { return }
            drop(current, animated: true)
        }
        return true
    }

    public static func cancel(_ id: String, in window: NSWindow?, animated: Bool) {
        for record in pending where record.launch.id == id && record.window === window {
            drop(record, animated: animated)
        }
        for landing in landings where landing.record.launch.id == id && landing.record.window === window {
            land(landing)
        }
    }

    static func targetId(_ value: Value) -> String? {
        switch value {
        case let .string(id): return id.isEmpty ? nil : id
        case let .record(r):
            guard let id = r["id"]?.asString, !id.isEmpty else { return nil }
            return id
        default: return nil
        }
    }

    static func hold(_ value: Value) -> Double {
        guard case let .record(r) = value, let hold = r["hold"]?.asDouble, hold.isFinite else { return 0.5 }
        return min(5, max(0, hold))
    }

    static func loomViews(in root: NSView) -> [LoomView] {
        var found: [LoomView] = []
        var stack = [root]
        while let view = stack.popLast() {
            if let loom = view as? LoomView { found.append(loom) }
            stack.append(contentsOf: view.subviews)
        }
        return found
    }

    static func overlay(in window: NSWindow) -> LoomPresentationHost? {
        guard let content = window.contentView else { return nil }
        let key = ObjectIdentifier(window)
        if let existing = overlays[key], existing.superview === content {
            if content.subviews.last !== existing { content.addSubview(existing, positioned: .above, relativeTo: nil) }
            return existing
        }
        overlays[key]?.removeFromSuperview()
        let created = LoomPresentationHost(frame: content.bounds)
        created.autoresizingMask = [.width, .height]
        created.layer?.masksToBounds = false
        content.addSubview(created, positioned: .above, relativeTo: nil)
        overlays[key] = created
        return created
    }

    static func releaseOverlay(_ window: NSWindow?) {
        guard let window else { return }
        let key = ObjectIdentifier(window)
        guard let overlay = overlays[key] else { return }
        let busy = pending.contains { $0.window === window && $0.parked != nil } || landings.contains { $0.record.window === window }
            || overlay.layer?.sublayers?.contains { $0.animation(forKey: dropKey) != nil } == true
        guard !busy else { return }
        overlay.removeFromSuperview()
        overlays[key] = nil
    }

    static func conceal(_ layer: CALayer) {
        let hide = CABasicAnimation(keyPath: "opacity")
        hide.fromValue = 0
        hide.toValue = 0
        hide.duration = 1
        hide.isRemovedOnCompletion = false
        hide.fillMode = .both
        layer.add(hide, forKey: concealKey)
    }

    static func reveal(_ record: LoomFlightRecord) {
        guard let source = record.launch.conceals else { return }
        let others = pending.contains { $0 !== record && $0.launch.conceals === source } || landings.contains { $0.record !== record && $0.record.launch.conceals === source }
        if !others { source.removeAnimation(forKey: concealKey) }
    }

    static func drop(_ record: LoomFlightRecord, animated: Bool) {
        pending.removeAll { $0 === record }
        if let parked = record.parked {
            record.parked = nil
            if animated, parked.superlayer != nil {
                CATransaction.begin()
                CATransaction.setCompletionBlock { [weak parked] in
                    parked?.removeFromSuperlayer()
                    releaseOverlay(record.window)
                }
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                let group = CAAnimationGroup()
                var animations: [CAAnimation] = [fade]
                if record.launch.dropScale != 1 {
                    let scale = CABasicAnimation(keyPath: "transform.scale")
                    scale.fromValue = 1
                    scale.toValue = record.launch.dropScale
                    animations.append(scale)
                }
                group.animations = animations
                group.duration = dropDuration
                group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                group.fillMode = .forwards
                group.isRemovedOnCompletion = false
                parked.add(group, forKey: dropKey)
                CATransaction.commit()
            } else {
                parked.removeFromSuperlayer()
            }
        }
        if record.landings == 0 { reveal(record) }
        releaseOverlay(record.window)
        changed()
    }

    static func land(_ landing: LoomFlightLanding) {
        guard let index = landings.firstIndex(where: { $0 === landing }) else { return }
        landings.remove(at: index)
        landing.record.landings -= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let view = landing.view, let element = landing.element {
            view.setFlightPresentation(element, host: nil)
        }
        landing.host.removeFromSuperview()
        if landing.record.landings == 0 { reveal(landing.record) }
        CATransaction.commit()
        releaseOverlay(landing.record.window)
        changed()
    }

    static func changed() {
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }
}

extension LoomView {
    @discardableResult
    public func launchFlight(_ id: String, snapshot: CGImage? = nil, snapshotFrame: CGRect? = nil, anchors: [String: CGPoint] = [:],
                             parks: Bool = false, timeout: Double = 1, dropScale: CGFloat = 1, conceals: Bool = false) -> Bool {
        guard let window, let root = runtime.root else { return false }
        var source: Element?
        if root.style.flightSource == id { source = root }
        if source == nil {
            root.forEachDescendant { e in
                if source == nil, e.style.flightSource == id, e.rendered { source = e }
            }
        }
        guard let source else { return false }
        let local = layoutFrame(of: source)
        guard local.width > 0, local.height > 0 else { return false }
        let frame = convert(local, to: nil)
        var image = snapshot
        let layer = source.renderObject as? CALayer
        if image == nil, let layer {
            image = LoomView.renderSnapshot([(layer, local)], union: local, scale: max(1, renderer.scale))
        }
        let launch = LoomFlightLaunch(id: id, frame: frame, cornerRadius: source.style.cornerRadius, snapshot: image,
                                      snapshotFrame: snapshotFrame.map { convert($0, to: nil) },
                                      anchors: anchors.mapValues { convert($0, to: nil) }, parks: parks, timeout: timeout,
                                      dropScale: dropScale, conceals: conceals ? layer : nil)
        return LoomFlights.launch(launch, in: window)
    }

    func setFlightPresentation(_ element: Element, host: LoomPresentationHost?) {
        var hosts: [(element: Element, host: LoomPresentationHost)] = renderer.presentations.values.compactMap { value in
            guard let e = value.element, let h = value.host, e !== element else { return nil }
            return (e, h)
        }
        if let host { hosts.append((element, host)) }
        setPresentationHosts(hosts)
    }

    func flushFlights() {
        guard !flushingFlights, !updating, let window else { return }
        guard !LoomFlights.landings.isEmpty || !LoomFlights.pending.isEmpty else { return }
        flushingFlights = true
        defer { flushingFlights = false }
        followFlights()
        guard runtime.document.hasFlightTargets, let root = runtime.root else { return }
        let records = LoomFlights.pending.filter { $0.window === window }
        guard !records.isEmpty else { return }
        var caught = false
        for record in records {
            var found: [Element] = []
            root.forEachDescendant { e in
                guard LoomFlights.targetId(e.style.flightTarget) == record.launch.id, e.rendered, e.renderObject != nil, !record.isKnown(e) else { return }
                found.append(e)
            }
            let frames = found.map { layoutFrame(of: $0) }
            guard !found.isEmpty, frames.allSatisfy({ $0.width > 0 && $0.height > 0 && visibleRect.contains($0.insetBy(dx: 1, dy: 1)) }) else { continue }
            catchFlight(record, targets: Array(zip(found, frames)), window: window)
            caught = true
        }
        if caught { update(force: false) }
    }

    private func catchFlight(_ record: LoomFlightRecord, targets: [(Element, CGRect)], window: NSWindow) {
        guard let overlay = LoomFlights.overlay(in: window) else { return }
        LoomFlights.pending.removeAll { $0 === record }
        record.caught = true
        let parked = record.parked
        record.parked = nil
        let launch = record.launch
        let source = convert(launch.frame, from: nil)
        let snapshotRect = convert(launch.snapshotFrame ?? launch.frame, from: nil)
        let union = targets.reduce(CGRect.null) { $0.union($1.1) }
        let since = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        parked?.removeFromSuperlayer()
        for (index, (element, frame)) in targets.enumerated() {
            let hold = LoomFlights.hold(element.style.flightTarget)
            let host = LoomPresentationHost(frame: overlay.convert(convert(frame, to: nil), from: nil))
            overlay.addSubview(host)
            let landing = LoomFlightLanding(record: record, view: self, element: element, host: host, until: since + hold)
            LoomFlights.landings.append(landing)
            record.landings += 1
            setFlightPresentation(element, host: host)
            func local(_ rect: CGRect) -> [String: Value] {
                ["x": .double(Double(rect.minX - frame.minX)), "y": .double(Double(rect.minY - frame.minY)),
                 "w": .double(Double(rect.width)), "h": .double(Double(rect.height))]
            }
            var anchors: [String: Value] = [:]
            for (name, point) in launch.anchors {
                let p = convert(point, from: nil)
                anchors[name] = .record(["x": .double(Double(p.x - frame.minX)), "y": .double(Double(p.y - frame.minY))])
            }
            var fields = local(source)
            fields["since"] = .double(since)
            fields["r"] = .double(Double(launch.cornerRadius))
            fields["tw"] = .double(Double(frame.width))
            fields["th"] = .double(Double(frame.height))
            fields["anchors"] = .record(LoomRecord(anchors))
            fields["ghost"] = launch.snapshot == nil ? .null : .string(record.ghost)
            fields["snapshot"] = .record(LoomRecord(local(snapshotRect)))
            fields["union"] = .record(LoomRecord(local(union)))
            fields["count"] = .int(targets.count)
            fields["index"] = .int(index)
            fields["id"] = .string(launch.id)
            var holder: Element? = element
            while let current = holder, current.style.onFlight == nil { holder = current.parent }
            if let holder, let action = holder.style.onFlight {
                runtime.perform(action: action, on: holder, arguments: [.record(LoomRecord(fields))])
            }
            let expected = ObjectIdentifier(landing)
            DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
                guard let current = LoomFlights.landings.first(where: { ObjectIdentifier($0) == expected }) else { return }
                LoomFlights.land(current)
            }
        }
        CATransaction.commit()
        LoomFlights.changed()
    }

    private func followFlights() {
        let mine = LoomFlights.landings.filter { $0.view === self }
        guard !mine.isEmpty else { return }
        for landing in mine {
            guard let element = landing.element, element.rendered, let overlay = landing.host.superview, let window, landing.record.window === window,
                  renderer.presentations[ObjectIdentifier(element)]?.element === element else {
                LoomFlights.land(landing)
                continue
            }
            let original = renderer.presentations[ObjectIdentifier(element)]?.originalFrame(in: renderer.root)
            let frame = original.map { viewRect(fromProjection: $0) } ?? layoutFrame(of: element)
            let target = overlay.convert(convert(frame, to: nil), from: nil)
            guard target != landing.host.frame else { continue }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            landing.host.frame = target
            CATransaction.commit()
        }
    }
}
