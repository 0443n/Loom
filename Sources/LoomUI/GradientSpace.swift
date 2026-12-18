import AppKit
import LoomCore

struct LoomGradientSpaces {
    struct Space {
        var offset: CGFloat
        var color: (CGFloat) -> CGColor
        var generation: Int
    }

    final class Binding {
        var space: String
        var samples: Int
        var sampleAt: CGFloat?
        var sampled: (top: CGFloat, height: CGFloat, generation: Int)?

        init(space: String, samples: Int, sampleAt: CGFloat?) {
            self.space = space
            self.samples = samples
            self.sampleAt = sampleAt
        }
    }

    static let defaultSamples = 8
    static let maxSamples = 64

    private(set) var spaces: [String: Space] = [:]
    private var bindings: NSMapTable<LoomGradientLayer, Binding>?
    private var generation = 0

    var hasBindings: Bool { (bindings?.count ?? 0) > 0 }

    mutating func set(_ name: String, offset: CGFloat, color: @escaping (CGFloat) -> CGColor) {
        generation &+= 1
        spaces[name] = Space(offset: offset, color: color, generation: generation)
    }

    mutating func move(_ name: String, offset: CGFloat) -> Bool {
        guard var space = spaces[name], space.offset != offset else { return false }
        space.offset = offset
        spaces[name] = space
        return true
    }

    mutating func remove(_ name: String) -> Bool {
        spaces.removeValue(forKey: name) != nil
    }

    func binding(_ layer: LoomGradientLayer) -> Binding? {
        bindings?.object(forKey: layer)
    }

    mutating func bind(_ layer: LoomGradientLayer, space: String, samples: Int, sampleAt: CGFloat? = nil) {
        let bindings: NSMapTable<LoomGradientLayer, Binding>
        if let existing = self.bindings {
            bindings = existing
        } else {
            bindings = .weakToStrongObjects()
            self.bindings = bindings
        }
        if let b = bindings.object(forKey: layer) {
            if b.space != space || b.samples != samples || b.sampleAt != sampleAt {
                b.space = space
                b.samples = samples
                b.sampleAt = sampleAt
                b.sampled = nil
            }
        } else {
            bindings.setObject(Binding(space: space, samples: samples, sampleAt: sampleAt), forKey: layer)
        }
    }

    func unbind(_ layer: LoomGradientLayer) -> Bool {
        guard let bindings, bindings.object(forKey: layer) != nil else { return false }
        bindings.removeObject(forKey: layer)
        return true
    }

    func resample(in root: CALayer, only name: String? = nil) {
        guard let bindings else { return }
        for case let layer as LoomGradientLayer in bindings.keyEnumerator().allObjects {
            guard let b = bindings.object(forKey: layer), name == nil || b.space == name else { continue }
            resample(layer, b, in: root)
        }
    }

    func resample(_ layer: LoomGradientLayer, in root: CALayer) {
        guard let b = binding(layer) else { return }
        resample(layer, b, in: root)
    }

    private func resample(_ layer: LoomGradientLayer, _ b: Binding, in root: CALayer) {
        guard layer.superlayer != nil else { return }
        guard let space = spaces[b.space] else {
            if b.sampled != nil || layer.colors != nil {
                b.sampled = nil
                layer.colors = nil
            }
            return
        }
        let top = space.offset + layer.convert(layer.bounds, to: root).minY
        let height = layer.bounds.height
        if let s = b.sampled, s.top == top, s.height == height, s.generation == space.generation { return }
        b.sampled = (top, height, space.generation)
        layer.colors = LoomGradientSpaces.colors(top: top, height: height, samples: b.samples, sampleAt: b.sampleAt, color: space.color)
    }

    static func colors(top: CGFloat, height: CGFloat, samples: Int, sampleAt: CGFloat? = nil, color: (CGFloat) -> CGColor) -> [CGColor] {
        let n = max(2, samples)
        if let sampleAt {
            let solid = color(top + sampleAt)
            return Array(repeating: solid, count: n)
        }
        return (0 ..< n).map { i in color(top + height * CGFloat(i) / CGFloat(n - 1)) }
    }

    static func sampleAt(_ g: LoomRecord) -> CGFloat? {
        guard let y = g["sampleAt"]?.asDouble, y.isFinite else { return nil }
        return CGFloat(y)
    }

    static func samples(_ g: LoomRecord) -> Int {
        guard let n = g["samples"]?.asDouble, n.isFinite else { return defaultSamples }
        return max(2, min(maxSamples, Int(n)))
    }
}

extension Renderer {
    func applySpaceGradient(_ l: LoomLayer, _ gradient: Value, _ fx: inout LoomEffectSublayers, name: String, samples: Int, sampleAt: CGFloat?) {
        let layer = fx.gradient ?? LoomGradientLayer()
        if fx.gradient == nil {
            l.paintHost.insertSublayer(layer, at: 0)
            l.hasEffectSublayers = true
            fx.gradient = layer
            if l.paintHost === l { fx.boxGradient = layer }
        }
        if layer.frame != l.bounds { layer.frame = l.bounds }
        if layer.cornerRadius != l.cornerRadius { layer.cornerRadius = l.cornerRadius }
        if layer.masksToBounds != (l.cornerRadius > 0) { layer.masksToBounds = l.cornerRadius > 0 }
        l.backgroundColor = nil
        if layer.applied != gradient {
            layer.applied = gradient
            layer.appliedTheme = -1
            layer.type = .axial
            layer.locations = nil
            layer.startPoint = CGPoint(x: 0.5, y: 0)
            layer.endPoint = CGPoint(x: 0.5, y: 1)
        }
        gradientSpaces.bind(layer, space: name, samples: samples, sampleAt: sampleAt)
        gradientSpaces.resample(layer, in: root)
    }
}

extension LoomView {
    public func setGradientSpace(_ name: String, offset: CGFloat, color: @escaping (CGFloat) -> CGColor) {
        renderer.gradientSpaces.set(name, offset: offset, color: color)
        resampleGradientSpace(name)
    }

    public func setGradientSpaceOffset(_ name: String, _ offset: CGFloat) {
        guard renderer.gradientSpaces.move(name, offset: offset) else { return }
        resampleGradientSpace(name)
    }

    public func removeGradientSpace(_ name: String) {
        guard renderer.gradientSpaces.remove(name) else { return }
        resampleGradientSpace(name)
    }

    private func resampleGradientSpace(_ name: String) {
        guard renderer.gradientSpaces.hasBindings else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        renderer.gradientSpaces.resample(in: renderer.root, only: name)
        CATransaction.commit()
    }
}
