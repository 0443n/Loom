import AppKit
import LoomCore

final class LoomPointerBinding {
    weak var reference: Element?
    weak var layer: LoomLayer?
    let specification: Value
    private let pitch: Double
    private let yaw: Double
    private let perspective: Double
    private let depth: Double
    private let scale: Double
    private let parallaxX: Double
    private let parallaxY: Double
    private let spring: Double
    private let origin: CGPoint?
    private let fit: Bool
    private let thickness: Double
    private let shift: Bool
    private let shiftOpacity: Double?
    private let rotate: Double
    private let raw: Bool
    let shaderArgument: Int?
    private let shaderInterval: Double
    private var shaderElapsed: Double = 0
    var rollPending = false
    private let colors: [CGColor]
    private let colorAxis: Int
    private(set) var pose = SIMD3<Double>.zero
    private var velocity = SIMD3<Double>.zero
    private var target = SIMD3<Double>.zero
    private var hostRoll: Double = 0
    private var documentRoll: Double = 0
    private(set) var roll: Double = 0
    private(set) var suspended = false
    private(set) var frozen = false
    private(set) var transform: CATransform3D?
    private(set) var shiftVisible = false
    var referenceId: String? { reference?.style.id }
    var hidesWithoutShift: Bool { shiftOpacity != nil }
    var dependsOnSize: Bool { origin != nil || fit || thickness != 0 || shiftOpacity != nil }
    var hasColors: Bool { !colors.isEmpty }

    init(layer: LoomLayer, reference: Element, specification: Value, colors: [CGColor] = []) {
        self.layer = layer
        self.reference = reference
        self.specification = specification
        func number(_ name: String, _ fallback: Double, _ bounds: ClosedRange<Double>) -> Double {
            guard let n = LoomSurfaceValues.field(specification, name)?.asDouble, n.isFinite else { return fallback }
            return min(bounds.upperBound, max(bounds.lowerBound, n))
        }
        pitch = number("pitch", 0, -180...180) * .pi / 180
        yaw = number("yaw", 0, -180...180) * .pi / 180
        perspective = number("perspective", 0, 0...65536)
        depth = number("translateZ", 0, -4096...4096)
        scale = number("scale", 1, 0.01...16)
        parallaxX = number("parallaxX", 0, -4096...4096)
        parallaxY = number("parallaxY", 0, -4096...4096)
        spring = number("returnSpring", 0.3, 0...4)
        if case let .list(items)? = LoomSurfaceValues.field(specification, "origin"), items.count == 2, let ox = items[0].asDouble, let oy = items[1].asDouble, ox.isFinite, oy.isFinite {
            origin = CGPoint(x: min(4, max(-4, ox)), y: min(4, max(-4, oy)))
        } else {
            origin = nil
        }
        fit = LoomSurfaceValues.field(specification, "fit")?.isTruthy ?? false
        thickness = number("thickness", 0, -4096...4096)
        shift = LoomSurfaceValues.field(specification, "shift")?.isTruthy ?? false
        if let threshold = LoomSurfaceValues.field(specification, "shiftOpacity")?.asDouble, threshold.isFinite {
            shiftOpacity = max(0, threshold)
        } else {
            shiftOpacity = nil
        }
        rotate = number("rotate", 0, -720...720) * .pi / 180
        raw = LoomSurfaceValues.field(specification, "raw")?.isTruthy ?? false
        let argument = number("shaderArgument", -1, -1...8)
        shaderArgument = (0..<8).contains(argument) && argument.rounded() == argument ? Int(argument) : nil
        let shaderFps = number("shaderFps", 0, 0...480)
        shaderInterval = shaderFps > 0 ? 1 / shaderFps : 0
        self.colors = colors
        colorAxis = number("colorAxis", 0, 0...1) >= 0.5 ? 1 : 0
    }

    var color: CGColor? {
        guard !colors.isEmpty else { return nil }
        let value = colorAxis == 0 ? argument.x : argument.y
        let position = ((value + 1) * (Float(colors.count - 1) / 2)).rounded()
        guard position.isFinite else { return colors[colors.count / 2] }
        return colors[min(colors.count - 1, max(0, Int(position)))]
    }

    func aim(_ point: CGPoint?, in view: LoomView) {
        target = .zero
        guard !suspended, let point, let reference, !reference.style.hidden, !reference.style.disabled else { return }
        let frame = reference.frame
        let parentPoint: CGPoint
        if let parent = reference.parent {
            guard let local = view.drawnContentPoint(point, in: parent) else { return }
            parentPoint = local
        } else { parentPoint = point }
        guard frame.width > 0, frame.height > 0, frame.contains(parentPoint) else { return }
        target = SIMD3((parentPoint.x - frame.midX) * 2 / frame.width, (parentPoint.y - frame.midY) * 2 / frame.height, 1)
    }

    var moving: Bool { !frozen && (pose != target || velocity != .zero) }

    func reset() {
        target = .zero
        velocity = .zero
        pose = .zero
        compose()
    }

    func adopt(_ other: LoomPointerBinding) {
        pose = other.pose
        velocity = other.velocity
    }

    @discardableResult
    func setRoll(_ value: Double) -> Bool {
        hostRoll = value.isFinite ? min(.pi, max(-.pi, value)) : 0
        return sumRolls()
    }

    private func sumRolls() -> Bool {
        let value = min(.pi, max(-.pi, hostRoll + documentRoll))
        guard value != roll else { return false }
        roll = value
        return true
    }

    func apply(_ controls: LoomPointerControls) -> (aims: Bool, rolls: Bool) {
        let aims = suspended != controls.suspended || frozen != controls.frozen
        suspended = controls.suspended
        frozen = controls.frozen
        documentRoll = controls.roll
        return (aims, sumRolls())
    }

    func shaderDue(throttled: Bool) -> Bool {
        guard throttled, shaderInterval > 0, moving else {
            shaderElapsed = 0
            return true
        }
        guard shaderElapsed + 0.001 >= shaderInterval else { return false }
        shaderElapsed = min(shaderElapsed - shaderInterval, shaderInterval)
        return true
    }

    func step(_ dt: Double) {
        shaderElapsed += dt
        let delta = target - pose
        if target.z == 0 && spring > 0 {
            let omega = 2 * Double.pi / max(0.01, spring)
            let decay = exp(-omega * dt)
            let slope = velocity + omega * pose
            pose = (pose + slope * dt) * decay
            velocity = (velocity - omega * slope * dt) * decay
            if max(abs(pose.x), abs(pose.y), abs(pose.z), abs(velocity.x), abs(velocity.y), abs(velocity.z)) < 0.0005 {
                reset()
                return
            }
        } else {
            let blend = 1 - pow(target.z == 0 ? 0.9 : 0.8, dt * 60)
            pose.x = abs(delta.x) < 0.0005 ? target.x : pose.x + delta.x * blend
            pose.y = abs(delta.y) < 0.0005 ? target.y : pose.y + delta.y * blend
            pose.z = abs(delta.z) < 0.005 ? target.z : pose.z + delta.z * (1 - pow(0.9, dt * 60))
            velocity = .zero
        }
        compose()
    }

    var pitchAngle: Double { -pitch * pose.y * pose.z }
    var yawAngle: Double { yaw * pose.x * pose.z + (yaw != 0 ? roll : 0) }

    var argument: SIMD4<Float> {
        let x = raw ? pose.x : pose.x * pose.z
        let y = raw ? pose.y : pose.y * pose.z
        return SIMD4(Float(x), Float(y), Float(pose.z), Float(roll))
    }

    func compose(size: CGSize? = nil, backingScale: CGFloat? = nil) {
        let size = size ?? layer?.bounds.size ?? .zero
        let x = pose.x * pose.z, y = pose.y * pose.z
        let rolled = yaw != 0 ? roll : 0
        let angleX = -pitch * y
        let angleY = yaw * x + rolled
        var matrix = CATransform3DIdentity
        if perspective > 0 {
            let strength = max(pose.z, rolled != 0 ? 1 : 0)
            matrix.m34 = -strength / max(1, perspective)
            if let origin {
                matrix.m31 = (origin.x - 0.5) * size.width * matrix.m34
                matrix.m32 = (origin.y - 0.5) * size.height * matrix.m34
            }
        }
        if pitch != 0 { matrix = CATransform3DRotate(matrix, angleX, 1, 0, 0) }
        if yaw != 0 || rolled != 0 { matrix = CATransform3DRotate(matrix, angleY, 0, 1, 0) }
        let px = raw ? pose.x : x, py = raw ? pose.y : y
        matrix = CATransform3DTranslate(matrix, px * parallaxX, py * parallaxY, pose.z * depth)
        let zoom = 1 + (scale - 1) * pose.z
        matrix = CATransform3DScale(matrix, zoom, zoom, 1)
        if rotate != 0 { matrix = CATransform3DRotate(matrix, rotate * px, 0, 0, 1) }
        if fit || thickness != 0 {
            var rotation = CATransform3DRotate(CATransform3DIdentity, angleX, 1, 0, 0)
            rotation = CATransform3DRotate(rotation, angleY, 0, 1, 0)
            let edge = CGPoint(x: -thickness * rotation.m31, y: -thickness * rotation.m32)
            var fitScale: CGFloat = 1
            let half = CGPoint(x: size.width / 2, y: size.height / 2)
            if fit, half.x > 0 {
                var reach: CGFloat = 0
                for corner in [CGPoint(x: -half.x, y: -half.y), CGPoint(x: half.x, y: -half.y), CGPoint(x: -half.x, y: half.y), CGPoint(x: half.x, y: half.y)] {
                    let w = corner.x * matrix.m14 + corner.y * matrix.m24 + matrix.m44
                    let projected = (corner.x * matrix.m11 + corner.y * matrix.m21 + matrix.m41) / (abs(w) < 0.0001 ? 0.0001 : w)
                    reach = max(reach, max(abs(projected), abs(projected + edge.x)))
                }
                fitScale = reach > half.x ? half.x / reach : 1
            }
            if fitScale != 1 { matrix = CATransform3DConcat(matrix, CATransform3DMakeScale(fitScale, fitScale, 1)) }
            if shift { matrix = CATransform3DConcat(matrix, CATransform3DMakeTranslation(edge.x * fitScale, edge.y * fitScale, 0)) }
            let pixels = backingScale ?? layer?.contentsScale ?? 2
            shiftVisible = shiftOpacity.map { hypot(edge.x, edge.y) * pixels > $0 } ?? true
        } else {
            shiftVisible = shiftOpacity == nil
        }
        transform = CATransform3DIsIdentity(matrix) ? nil : matrix
    }
}

struct LoomPointerControls: Equatable {
    static let fields = ["roll", "suspended", "frozen"]
    var roll: Double = 0
    var suspended = false
    var frozen = false

    static func split(_ specification: Value) -> (specification: Value, controls: LoomPointerControls) {
        guard case let .record(record) = specification, fields.contains(where: { record[$0] != nil }) else { return (specification, LoomPointerControls()) }
        var controls = LoomPointerControls()
        if let roll = record["roll"]?.asDouble, roll.isFinite { controls.roll = min(.pi, max(-.pi, roll)) }
        controls.suspended = record["suspended"]?.isTruthy ?? false
        controls.frozen = record["frozen"]?.isTruthy ?? false
        var rest: [String: Value] = [:]
        for (key, value) in record where !fields.contains(key) { rest[key] = value }
        return (.record(LoomRecord(rest)), controls)
    }
}

public struct LoomPointerState: Equatable {
    public var x: Double
    public var y: Double
    public var hover: Double
    public var roll: Double
    public var pitch: Double
    public var yaw: Double

    public init(x: Double = 0, y: Double = 0, hover: Double = 0, roll: Double = 0, pitch: Double = 0, yaw: Double = 0) {
        self.x = x
        self.y = y
        self.hover = hover
        self.roll = roll
        self.pitch = pitch
        self.yaw = yaw
    }
}

final class LoomPointerTransforms {
    weak var view: LoomView?
    private var bindings: [ObjectIdentifier: LoomPointerBinding] = [:]
    private var cancel: (() -> Void)?
    private var observer: NSObjectProtocol?
    private var point: CGPoint?
    private var rolls: [String: Double] = [:]
    private var frozen = false

    init(view: LoomView) {
        self.view = view
        frozen = view.freezesPointerTransforms
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { self?.reset() }
        }
    }

    deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        cancel?()
    }

    func bind(_ binding: LoomPointerBinding, to layer: LoomLayer) {
        guard let view else { return }
        let reference = binding.referenceId
        let previous = bindings[ObjectIdentifier(layer)]
        if let peer = previous.flatMap({ $0.referenceId == reference ? $0 : nil }) ?? bindings.values.first(where: { reference != nil && $0.referenceId == reference }) {
            binding.adopt(peer)
        }
        bindings[ObjectIdentifier(layer)] = binding
        layer.surfaceIfNeeded().pointer = binding
        if let id = binding.referenceId, let roll = rolls[id] { binding.setRoll(roll) }
        binding.aim(point, in: view)
        binding.compose()
        startIfNeeded()
    }

    func setRoll(_ roll: Double, reference: String) {
        rolls[reference] = roll == 0 ? nil : roll
        var changed: [LoomPointerBinding] = []
        for binding in bindings.values where binding.referenceId == reference {
            if binding.setRoll(roll) { changed.append(binding) }
        }
        guard !changed.isEmpty else { return }
        if cancel != nil {
            for binding in changed { binding.rollPending = true }
            return
        }
        LoomFrameCommit.frame(bracket: true) {
            CATransaction.setDisableActions(true)
            for binding in changed {
                binding.compose()
                apply(binding)
            }
        }
        view?.pointerPosesChanged()
    }

    func update(_ binding: LoomPointerBinding, _ controls: LoomPointerControls) {
        guard let view else { return }
        let changed = binding.apply(controls)
        if changed.aims {
            binding.aim(point, in: view)
            startIfNeeded()
        }
        guard changed.rolls else { return }
        if cancel != nil {
            binding.rollPending = true
            return
        }
        binding.compose()
        apply(binding)
        view.pointerPosesChanged()
    }

    func state(of layer: LoomLayer) -> LoomPointerState? {
        guard let binding = bindings[ObjectIdentifier(layer)] else { return nil }
        let pose = binding.pose
        let x = pose.x * pose.z, y = pose.y * pose.z
        return LoomPointerState(x: x, y: y, hover: pose.z, roll: binding.roll, pitch: binding.pitchAngle, yaw: binding.yawAngle)
    }

    func remove(_ layer: LoomLayer) {
        bindings.removeValue(forKey: ObjectIdentifier(layer))
        layer.surface?.pointer = nil
        if bindings.isEmpty {
            stop()
            view?.renderer.pointerTransforms = nil
        }
    }

    func move(to point: CGPoint?) {
        guard let view else { return }
        self.point = point
        guard !frozen else { return }
        for binding in bindings.values { binding.aim(point, in: view) }
        startIfNeeded()
    }

    func setFrozen(_ value: Bool) {
        guard frozen != value else { return }
        frozen = value
        if value {
            stop()
        } else {
            move(to: point)
        }
    }

    private func startIfNeeded() {
        guard !frozen, cancel == nil, let view, bindings.values.contains(where: { $0.moving }),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let tick: (Double) -> Void = { [weak self] dt in self?.step(dt) }
        cancel = view.trust == .untrusted ? view.loomFrames(maxFps: 30, tick) : view.loomScrollFrames(tick)
    }

    private func stop() {
        let old = cancel
        cancel = nil
        old?()
        let pending = bindings.values.filter { $0.rollPending }
        guard !pending.isEmpty else { return }
        LoomFrameCommit.frame(bracket: true) {
            CATransaction.setDisableActions(true)
            for binding in pending {
                binding.rollPending = false
                binding.compose()
                apply(binding)
            }
        }
        view?.pointerPosesChanged()
    }

    func reset() {
        point = nil
        stop()
        LoomFrameCommit.frame(bracket: true) {
            for binding in bindings.values {
                binding.reset()
                apply(binding)
            }
        }
    }

    private func step(_ dt: Double) {
        guard let view else { stop(); return }
        let period = view.frameClock?.framePeriod ?? 0
        let seconds = min(0.1, dt > 0 ? dt : period > 0 ? period : 1 / 60)
        var moving = false
        LoomFrameCommit.frame(bracket: true) {
            CATransaction.setDisableActions(true)
            for binding in bindings.values where binding.moving || binding.rollPending {
                binding.rollPending = false
                if binding.moving {
                    binding.step(seconds)
                } else {
                    binding.compose()
                }
                apply(binding, throttled: true)
                if binding.moving { moving = true }
            }
        }
        if !moving { stop() }
        view.pointerPosesChanged()
    }

    func apply(_ binding: LoomPointerBinding, throttled: Bool = false) {
        guard let layer = binding.layer, let element = layer.owner else { return }
        view?.renderer.applyTransform(element, layer, element.style)
        if binding.hidesWithoutShift {
            let opacity: Float = binding.shiftVisible ? Float(element.style.opacity) : 0
            if layer.opacity != opacity { layer.opacity = opacity }
        }
        if let index = binding.shaderArgument, let shader = layer.shader, binding.shaderDue(throttled: throttled) {
            shader.setPointerArgument(index, binding.argument)
        }
        if let color = binding.color, layer.shader == nil, layer.backgroundColor != color {
            layer.backgroundColor = color
        }
    }
}

extension Renderer {
    func bindPointer(_ layer: LoomLayer, _ element: Element) {
        guard let view = hostView as? LoomView else { return }
        let (spec, controls) = LoomPointerControls.split(element.style.pointerTransform)
        var reference: Element? = element
        if let id = LoomSurfaceValues.field(spec, "reference")?.asString {
            while let candidate = reference, candidate.style.id != id { reference = candidate.parent }
        }
        let previous = layer.surface?.pointer
        guard case .record = spec, let reference else {
            pointerTransforms?.remove(layer)
            if previous?.hasColors == true { layer.backgroundColor = theme.colorOrNil(element.style.background) }
            applyTransform(element, layer, element.style)
            return
        }
        if let binding = previous, binding.specification == spec, binding.reference === reference {
            pointerTransforms?.update(binding, controls)
            if binding.dependsOnSize {
                binding.compose()
                pointerTransforms?.apply(binding)
            } else if binding.hasColors {
                pointerTransforms?.apply(binding)
            }
            return
        }
        let driver = pointerTransforms ?? LoomPointerTransforms(view: view)
        pointerTransforms = driver
        let binding = LoomPointerBinding(layer: layer, reference: reference, specification: spec, colors: pointerColors(spec))
        if previous?.hasColors == true, !binding.hasColors { layer.backgroundColor = theme.colorOrNil(element.style.background) }
        _ = binding.apply(controls)
        driver.bind(binding, to: layer)
        driver.apply(binding)
    }

    private func pointerColors(_ spec: Value) -> [CGColor] {
        guard case let .list(items)? = LoomSurfaceValues.field(spec, "colors"), !items.isEmpty, items.count <= 4096 else { return [] }
        var colors: [CGColor] = []
        colors.reserveCapacity(items.count)
        for item in items {
            guard let ref = ColorRef(item), let color = theme.colorOrNil(ref) else { return [] }
            colors.append(color)
        }
        return colors
    }
}
