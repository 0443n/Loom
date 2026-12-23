import AppKit
import LoomCore

public struct LoomRowMotionPlan {
    public var slides = false
    public var resizes = false
    public var fadeIn: Set<AnyHashable> = []
    public var fadeOut: Set<AnyHashable> = []
    public var enterOffset: [AnyHashable: CGFloat] = [:]
    public var follows = false
    public var anchor: AnyHashable?
    public var clips: Set<AnyHashable> = []

    public init(slides: Bool = false, resizes: Bool = false, fadeIn: Set<AnyHashable> = [], fadeOut: Set<AnyHashable> = [], enterOffset: [AnyHashable: CGFloat] = [:], follows: Bool = false, anchor: AnyHashable? = nil, clips: Set<AnyHashable> = []) {
        self.slides = slides
        self.resizes = resizes
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.enterOffset = enterOffset
        self.follows = follows
        self.anchor = anchor
        self.clips = clips
    }

    public mutating func merge(_ other: LoomRowMotionPlan) {
        slides = slides || other.slides
        follows = follows || other.follows
        anchor = anchor ?? other.anchor
        resizes = resizes || other.resizes
        fadeIn.formUnion(other.fadeIn)
        fadeOut.formUnion(other.fadeOut)
        enterOffset.merge(other.enterOffset) { _, new in new }
        clips.formUnion(other.clips)
    }

    public var isEmpty: Bool {
        !slides && !resizes && fadeIn.isEmpty && fadeOut.isEmpty && enterOffset.isEmpty
    }
}

public final class LoomRowMotion {
    public struct Policy {
        public let duration: Double
        public let curve: CAMediaTimingFunctionName
        public let resizeTolerance: CGFloat
        public let entryDirectives: [Int]
        public let clippingDirectives: [Bool]

        public init(document: Document?) {
            duration = document?.meta["duration"]?.asDouble ?? 0.2
            curve = CAMediaTimingFunctionName(rawValue: document?.meta["curve"]?.asString ?? "easeOut")
            resizeTolerance = CGFloat(document?.meta["resizeTolerance"]?.asDouble ?? 0.5)
            let entry = document?.state.first { $0.name == "entryDirectives" }?.initial.asList?.compactMap(\.asInt) ?? []
            entryDirectives = entry.count == 128 ? entry : [Int](repeating: 0, count: 128)
            let clipping = document?.state.first { $0.name == "clippingDirectives" }?.initial.asList?.map(\.isTruthy) ?? []
            clippingDirectives = clipping.count == 32 ? clipping : [Bool](repeating: false, count: 32)
        }

        public var timing: CAMediaTimingFunction { CAMediaTimingFunction(name: curve) }
    }

    public static let positionKey = "tableRowResize.position"
    public static let boundsKey = "tableRowResize.bounds"
    public static let enterKey = "historyRowEnter.position"
    public static let clipKey = "historyRowClip"
    public static let innerKey = "tableRowResize.inner"
    static let fadeKey = "opacity"

    public let policy: Policy
    public var isActive: Bool { depth > 0 }

    private struct Captured {
        let frame: CGRect
        let wasClipping: Bool
        let drawnFrames: [ObjectIdentifier: CGRect]
        let nativeFrames: [ObjectIdentifier: CGRect]
        let inner: [ObjectIdentifier: CGFloat]
    }

    public struct Target {
        public let layers: [CALayer]
        public var frame: CGRect
        public let isLayerless: Bool
        public let natives: [CALayer]
        public var hostedView: NSView?
        public var isClipping: Bool

        public init(layers: [CALayer], frame: CGRect, isLayerless: Bool, natives: [CALayer], hostedView: NSView? = nil, isClipping: Bool = false) {
            self.layers = layers
            self.frame = frame
            self.isLayerless = isLayerless
            self.natives = natives
            self.hostedView = hostedView
            self.isClipping = isClipping
        }
    }

    private var depth = 0
    private var captured: [AnyHashable: Captured] = [:]
    private var ghosts: [AnyHashable: (image: CGImage, frame: CGRect)] = [:]
    private var fading: [AnyHashable: CALayer] = [:]
    private var pending = LoomRowMotionPlan()
    private var originalKeepMargin: CGFloat?
    private var raisedKeepMargin: CGFloat?
    private var keepMarginGeneration = 0
    public var scheduleRestore: (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public init(policy: Policy) {
        self.policy = policy
    }

    public func begin(view: LoomView?, removing: Set<AnyHashable> = [], reshaping: Set<AnyHashable> = [], targets: (LoomView, CALayer) -> [AnyHashable: Target]) {
        depth += 1
        guard depth == 1 else { return }
        captured.removeAll(keepingCapacity: true)
        ghosts.removeAll(keepingCapacity: true)
        pending = LoomRowMotionPlan()
        guard let view, !view.renderer.rescaling, let root = view.layer else { return }
        let targets = targets(view, root)
        if !targets.isEmpty {
            let margins = view.renderMargins
            if margins.keep < view.bounds.height {
                originalKeepMargin = originalKeepMargin ?? margins.keep
                raisedKeepMargin = view.bounds.height
                view.renderMargins = (margins.create, view.bounds.height)
            }
        }
        for (id, target) in targets {
            var drawnFrames: [ObjectIdentifier: CGRect] = [:]
            if target.hostedView == nil {
                for layer in target.layers where target.isLayerless || layer !== target.layers.first {
                    if let frame = Self.frame(of: layer, presented: true, in: root) {
                        drawnFrames[ObjectIdentifier(layer)] = frame
                    }
                }
            }
            var nativeFrames: [ObjectIdentifier: CGRect] = [:]
            for layer in target.natives {
                if let frame = Self.frame(of: layer, presented: true, in: root) {
                    nativeFrames[ObjectIdentifier(layer)] = frame
                }
            }
            var inner: [ObjectIdentifier: CGFloat] = [:]
            if target.hostedView == nil, reshaping.contains(id) {
                for layer in target.layers {
                    Self.captureInner(layer, root: root, into: &inner)
                }
            }
            captured[id] = Captured(frame: target.frame, wasClipping: target.isClipping, drawnFrames: drawnFrames, nativeFrames: nativeFrames, inner: inner)
            if removing.contains(id), let image = Self.snapshot(target, root: root) {
                ghosts[id] = (image, target.frame)
            }
        }
    }

    public func end(_ motion: LoomRowMotionPlan, view: LoomView?, targets: (LoomView, CALayer) -> [AnyHashable: Target]) {
        pending.merge(motion)
        depth -= 1
        guard depth == 0 else { return }
        defer {
            if let view { restoreKeepMargin(in: view) }
            captured.removeAll(keepingCapacity: true)
            ghosts.removeAll(keepingCapacity: true)
            pending = LoomRowMotionPlan()
        }
        let motion = pending
        guard !motion.isEmpty || !fading.isEmpty, let view, !view.renderer.rescaling, let root = view.layer else { return }
        var targets = targets(view, root)
        if !fading.isEmpty {
            for id in targets.keys {
                fading.removeValue(forKey: id)?.removeFromSuperlayer()
            }
            guard !motion.isEmpty else { return }
        }
        let down: CGFloat = view.isFlipped ? 1 : -1
        let held = motion.anchor.flatMap { anchor in targets[anchor].flatMap { self.heldShift(captured[anchor], $0, root: root) } } ?? 0
        if held != 0 {
            targets = targets.mapValues { target in
                var shown = target
                shown.frame = target.frame.offsetBy(dx: 0, dy: held)
                return shown
            }
        }
        func settled(_ layer: CALayer) -> CGRect? {
            Self.frame(of: layer, presented: false, in: root)?.offsetBy(dx: 0, dy: held)
        }
        let transition = (motion.slides ? 1 : 0) | (motion.resizes ? 2 : 0)
        CATransaction.begin()
        for (id, target) in targets {
            let previous = captured[id]
            let offset = motion.enterOffset[id]
            let isHosted = target.hostedView != nil
            let fadingIn = motion.fadeIn.contains(id)
            let entryFacts = transition | (previous != nil ? 4 : 0) | (offset != nil ? 8 : 0) | (isHosted ? 16 : 0)
                | (fadingIn ? 32 : 0) | (fadingIn && motion.fadeOut.contains(id) ? 64 : 0)
            let entry = policy.entryDirectives[entryFacts]
            let entering = entry & 2 != 0
            let old = entry & 1 != 0 ? previous?.frame : entering ? offset.map { target.frame.offsetBy(dx: 0, dy: $0 * down) } : nil
            let fades = entry & 4 != 0
            let reshaped = previous.map {
                abs($0.frame.height - target.frame.height) > policy.resizeTolerance || abs($0.frame.width - target.frame.width) > policy.resizeTolerance
            } ?? false
            for layer in target.layers {
                if let old {
                    if let from = previous?.drawnFrames[ObjectIdentifier(layer)],
                       let to = settled(layer) {
                        moveDrawnLayer(layer, from: from, to: to, in: root, resizes: motion.resizes)
                    } else {
                        animate(layer, from: old, to: target.frame, root: root, entering: entering, resizes: motion.resizes)
                    }
                    if reshaped, !entering, let previous, !previous.inner.isEmpty, let to = settled(layer) {
                        let start = previous.drawnFrames[ObjectIdentifier(layer)]?.minY ?? (old.minY + to.minY - target.frame.minY)
                        holdInner(layer, start: start, end: to.minY, captured: previous.inner, root: root, shift: held)
                    }
                }
                if fades {
                    fadeIn(layer)
                }
            }
            if motion.resizes, reshaped, let previous {
                let clipFacts = 3 | (isHosted ? 4 : 0)
                    | (previous.wasClipping ? 8 : 0) | (motion.clips.contains(id) ? 16 : 0)
                if policy.clippingDirectives[clipFacts] {
                    let row = target.frame.offsetBy(dx: 0, dy: -held)
                    for layer in target.layers {
                        clip(layer, row: row, from: previous.frame.height, down: down, root: root)
                    }
                }
            }
            for layer in target.natives {
                if let old {
                    if !entering, let from = previous?.nativeFrames[ObjectIdentifier(layer)], let to = settled(layer) {
                        move(layer, from: from, to: to, root: root)
                    } else {
                        animate(layer, from: old, to: target.frame, root: root, entering: entering, resizes: false)
                    }
                }
                if fades {
                    fadeIn(layer)
                }
            }
        }
        for id in motion.fadeOut where targets[id] == nil {
            guard let ghost = ghosts[id] else { continue }
            let layer = CALayer()
            layer.contents = ghost.image
            layer.contentsGravity = .resize
            layer.frame = ghost.frame
            layer.zPosition = 1
            fading.updateValue(layer, forKey: id)?.removeFromSuperlayer()
            root.addSublayer(layer)
            layer.opacity = 0
            fadeOutGhost(layer, id: id)
        }
        CATransaction.commit()
    }

    private func fadeIn(_ layer: CALayer) {
        layer.add(Self.opacity(from: 0, to: layer.opacity, duration: policy.duration), forKey: Self.fadeKey)
    }

    static func cancelEntrance(of element: Element, in view: LoomView) {
        let layers = renderLayers(in: element)
        for layer in layers + nativeLayers(in: element, view: view, rowLayers: layers) {
            for key in [fadeKey, positionKey, enterKey, boundsKey] { layer.removeAnimation(forKey: key) }
        }
    }

    private func fadeOutGhost(_ layer: CALayer, id: AnyHashable) {
        let animation = Self.opacity(from: 1, to: 0, duration: policy.duration)
        animation.delegate = LoomAnimationCompletion { [weak self, weak layer] _ in
            layer?.removeFromSuperlayer()
            if let self, self.fading[id] === layer { self.fading.removeValue(forKey: id) }
        }
        layer.add(animation, forKey: Self.fadeKey)
    }

    private static func opacity(from: Float, to: Float, duration: Double) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = NSNumber(value: from)
        animation.toValue = NSNumber(value: to)
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        animation.isRemovedOnCompletion = true
        animation.fillMode = .forwards
        return animation
    }

    private func clip(_ layer: CALayer, row: CGRect, from old: CGFloat, down: CGFloat, root: CALayer) {
        let reused = layer.mask?.name == Self.clipKey ? layer.mask : nil
        guard layer.mask == nil || reused != nil, abs(old - row.height) > policy.resizeTolerance else { return }
        let wide = row.insetBy(dx: -row.width, dy: 0)
        func region(_ height: CGFloat) -> CGRect {
            let top = down > 0 ? row.minY : row.maxY - height
            return layer.convert(CGRect(x: wide.minX, y: top, width: wide.width, height: height), from: root)
        }
        let start = region(old)
        let end = region(row.height)
        let mask = reused ?? CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.name = Self.clipKey
        mask.backgroundColor = NSColor.black.cgColor
        mask.frame = end
        layer.mask = mask
        CATransaction.commit()
        let bounds = Self.boundsAnimation(from: CGRect(origin: .zero, size: start.size), to: CGRect(origin: .zero, size: end.size))
        let position = Self.positionAnimation(from: CGPoint(x: start.midX, y: start.midY), to: CGPoint(x: end.midX, y: end.midY))
        let group = CAAnimationGroup()
        group.animations = [bounds, position]
        group.duration = policy.duration
        group.timingFunction = policy.timing
        group.isRemovedOnCompletion = true
        group.delegate = LoomAnimationCompletion { [weak layer, weak mask] finished in
            guard let layer, let mask, layer.mask === mask else { return }
            if finished || mask.animation(forKey: LoomRowMotion.clipKey) == nil { layer.mask = nil }
        }
        mask.removeAnimation(forKey: Self.clipKey)
        mask.add(group, forKey: Self.clipKey)
    }

    private func heldShift(_ previous: Captured?, _ target: Target, root: CALayer) -> CGFloat? {
        guard let previous else { return nil }
        if target.hostedView != nil || !target.isLayerless {
            return previous.frame.minY - target.frame.minY
        }
        for layer in target.layers {
            if let from = previous.drawnFrames[ObjectIdentifier(layer)], let to = Self.frame(of: layer, presented: false, in: root) {
                return from.minY - to.minY
            }
        }
        return nil
    }

    private func restoreKeepMargin(in view: LoomView) {
        guard let keepMargin = originalKeepMargin else { return }
        let expectedRaised = raisedKeepMargin
        keepMarginGeneration &+= 1
        let generation = keepMarginGeneration
        scheduleRestore(policy.duration) { [weak self, weak view] in
            guard let self, self.keepMarginGeneration == generation else { return }
            if let view, expectedRaised == nil || view.renderMargins.keep == expectedRaised {
                view.renderMargins = (view.renderMargins.create, keepMargin)
            }
            self.originalKeepMargin = nil
            self.raisedKeepMargin = nil
        }
    }

    private func animate(_ layer: CALayer, from old: CGRect, to new: CGRect, root: CALayer, entering: Bool, resizes: Bool) {
        guard let superlayer = layer.superlayer else { return }
        let sign = Self.axisSign(from: root, to: superlayer)
        let delta = (old.minY - new.minY) * sign
        move(layer, delta: NSMakePoint(0, delta), entering: entering)
        if resizes, !entering, layer.delegate is NSView, abs(old.height - new.height) > 0.25 {
            layer.removeAnimation(forKey: Self.boundsKey)
            let bounds = Self.boundsAnimation(from: NSMakeRect(layer.bounds.minX, layer.bounds.minY, layer.bounds.width, old.height), to: layer.bounds)
            bounds.duration = policy.duration
            bounds.timingFunction = policy.timing
            bounds.isRemovedOnCompletion = true
            layer.add(bounds, forKey: Self.boundsKey)
        }
    }

    public func move(_ layer: CALayer, from old: CGRect, to new: CGRect, root: CALayer) {
        guard let superlayer = layer.superlayer else { return }
        let a = superlayer.convert(old, from: root).origin
        let b = superlayer.convert(new, from: root).origin
        move(layer, delta: CGPoint(x: a.x - b.x, y: a.y - b.y))
    }

    private func moveDrawnLayer(_ layer: CALayer, from old: CGRect, to new: CGRect, in root: CALayer, resizes: Bool) {
        guard let superlayer = layer.superlayer else { return }
        let animatesBounds = resizes && layer.animation(forKey: "bounds") != nil
        let from = superlayer.convert(CGPoint(x: old.midX, y: animatesBounds ? old.midY : old.minY), from: root)
        let to = superlayer.convert(CGPoint(x: new.midX, y: animatesBounds ? new.midY : new.minY), from: root)
        if resizes {
            layer.removeAnimation(forKey: "position")
        }
        move(layer, delta: CGPoint(x: resizes ? from.x - to.x : 0, y: from.y - to.y))
    }

    private func move(_ layer: CALayer, delta: CGPoint, entering: Bool = false) {
        layer.removeAnimation(forKey: Self.positionKey)
        layer.removeAnimation(forKey: Self.enterKey)
        guard abs(delta.x) > 0.25 || abs(delta.y) > 0.25 else { return }
        layer.add(Self.slide(from: delta, duration: policy.duration, timing: policy.timing), forKey: entering ? Self.enterKey : Self.positionKey)
    }

    private static func boundsAnimation(from start: CGRect, to end: CGRect) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "bounds")
        animation.fromValue = NSValue(rect: start)
        animation.toValue = NSValue(rect: end)
        return animation
    }

    public static func positionAnimation(from start: CGPoint, to end: CGPoint) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "position")
        animation.fromValue = NSValue(point: start)
        animation.toValue = NSValue(point: end)
        return animation
    }

    public static func slide(from offset: CGPoint, duration: Double, timing: CAMediaTimingFunction) -> CABasicAnimation {
        let animation = positionAnimation(from: offset, to: .zero)
        animation.isAdditive = true
        animation.duration = duration
        animation.timingFunction = timing
        return animation
    }

    public static func verticalKeyframes(values: [NSValue], keyTimes: [NSNumber], duration: Double) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "position")
        animation.values = values
        animation.keyTimes = keyTimes
        animation.calculationMode = .linear
        animation.isAdditive = true
        animation.duration = duration
        return animation
    }

    public static func glide(values: [CGFloat], keyTimes: [NSNumber], beginTime: Double, duration: Double) -> CAKeyframeAnimation {
        let animation = verticalKeyframes(values: values.map { NSValue(point: NSMakePoint(0, $0)) }, keyTimes: keyTimes, duration: duration)
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        animation.beginTime = beginTime
        return animation
    }

    private static func captureInner(_ layer: CALayer, root: CALayer, into result: inout [ObjectIdentifier: CGFloat], depth: Int = 0) {
        guard depth < 12 else { return }
        for child in layer.sublayers ?? [] {
            guard result.count < 160 else { return }
            if let frame = frame(of: child, presented: true, in: root) {
                result[ObjectIdentifier(child)] = frame.minY
            }
            captureInner(child, root: root, into: &result, depth: depth + 1)
        }
    }

    private static func movesItself(_ layer: CALayer) -> Bool {
        for key in layer.animationKeys() ?? [] where key != innerKey && key != positionKey && key != enterKey {
            guard let animation = layer.animation(forKey: key) as? CAPropertyAnimation, let path = animation.keyPath else { continue }
            if path.hasPrefix("position") || path.hasPrefix("transform") || path == "bounds" || path.hasPrefix("bounds.") {
                return true
            }
        }
        return false
    }

    private func holdInner(_ layer: CALayer, start: CGFloat, end: CGFloat, captured: [ObjectIdentifier: CGFloat], root: CALayer, shift: CGFloat, depth: Int = 0) {
        guard depth < 12 else { return }
        for child in layer.sublayers ?? [] {
            guard let target = Self.frame(of: child, presented: false, in: root)?.offsetBy(dx: 0, dy: shift) else { continue }
            let relative = target.minY - end
            let carried = start + relative
            let old = captured[ObjectIdentifier(child)]
            if let old, !Self.movesItself(child) {
                child.removeAnimation(forKey: Self.innerKey)
                let own = old - carried
                if abs(own) > 0.5 {
                    child.add(Self.slide(from: NSMakePoint(0, own * Self.axisSign(from: root, to: layer)), duration: policy.duration, timing: policy.timing), forKey: Self.innerKey)
                }
            }
            holdInner(child, start: old ?? carried, end: target.minY, captured: captured, root: root, shift: shift, depth: depth + 1)
        }
    }

    private static func axisSign(from root: CALayer, to target: CALayer) -> CGFloat {
        let a = target.convert(CGPoint(x: 0, y: 0), from: root)
        let b = target.convert(CGPoint(x: 0, y: 1), from: root)
        return b.y - a.y >= 0 ? 1 : -1
    }

    public static func frame(of layer: CALayer, presented: Bool, in root: CALayer) -> CGRect? {
        guard let superlayer = layer.superlayer else { return nil }
        if presented, LoomLayerPresentation.evaluatesAnimations {
            return LoomLayerPresentation.frame(of: layer, in: root, through: gliding(above: layer, below: root))
        }
        if presented, let presentation = layer.presentation(), let ancestor = root.presentation() {
            if let content = gliding(above: layer, below: root), let moving = content.presentation() {
                return root.convert(presentation.convert(presentation.bounds, to: moving), from: content)
            }
            return presentation.convert(presentation.bounds, to: ancestor)
        }
        return root.convert(layer.frame, from: superlayer)
    }

    private static func gliding(above layer: CALayer, below root: CALayer) -> CALayer? {
        let key = LoomView.glideAnimationKey
        var node = layer.superlayer
        while let current = node, current !== root {
            if current.animation(forKey: key) != nil { return current }
            node = current.superlayer
        }
        return nil
    }

    public static func hostedTarget(_ view: NSView, root: CALayer, presented: Bool) -> Target? {
        guard view.superview != nil, let layer = view.layer, let frame = frame(of: layer, presented: presented, in: root) else { return nil }
        return Target(layers: [layer], frame: frame, isLayerless: false, natives: [], hostedView: view)
    }

    public static func drawnTarget(of element: Element, view: LoomView, root: CALayer, presented: Bool) -> Target? {
        let layers = renderLayers(in: element)
        let natives = nativeLayers(in: element, view: view, rowLayers: layers)
        let rowLayer = element.renderObject as? CALayer
        var frame = rowLayer.flatMap { Self.frame(of: $0, presented: presented, in: root) } ?? view.rect(of: element)
        var isClipping = false
        if presented {
            if rowLayer == nil,
               let moving = (layers + natives).first(where: { $0.animation(forKey: positionKey) != nil || $0.animation(forKey: enterKey) != nil }),
               let from = Self.frame(of: moving, presented: true, in: root), let to = Self.frame(of: moving, presented: false, in: root) {
                frame.origin.y += from.minY - to.minY
            }
            if let layer = layers.first(where: { $0.mask?.name == clipKey }), let mask = layer.mask, let shown = LoomLayerPresentation.shownBounds(of: mask) {
                frame.size.height = layer.convert(CGRect(origin: .zero, size: shown.size), to: root).height
                isClipping = true
            }
        }
        guard !layers.isEmpty || !natives.isEmpty else { return nil }
        return Target(layers: layers, frame: frame, isLayerless: rowLayer == nil, natives: natives, isClipping: isClipping)
    }

    public static func renderLayers(in element: Element) -> [CALayer] {
        var layers: [CALayer] = []
        func collect(_ element: Element, under coveringLayer: CALayer?) {
            var coveringLayer = coveringLayer
            if let layer = element.renderObject as? CALayer, element.rendered, layer.superlayer != nil,
               coveringLayer.map({ !isDescendant(layer, of: $0) }) ?? true {
                layers.append(layer)
                coveringLayer = layer
            }
            for child in element.children {
                collect(child, under: coveringLayer)
            }
        }
        collect(element, under: nil)
        return layers
    }

    public static func nativeLayers(in element: Element, view: LoomView, rowLayers: [CALayer]) -> [CALayer] {
        var layers: [CALayer] = []
        func collect(_ child: Element) {
            guard child.kind == .media, let layer = view.nativeView(for: child)?.layer,
                  layer.superlayer != nil, !layers.contains(where: { $0 === layer }) else { return }
            if rowLayers.contains(where: { isDescendant(layer, of: $0) }) { return }
            layers.append(layer)
        }
        collect(element)
        element.forEachDescendant(collect)
        return layers
    }

    private static func isDescendant(_ layer: CALayer, of ancestor: CALayer) -> Bool {
        var parent: CALayer? = layer
        while let current = parent {
            if current === ancestor { return true }
            parent = current.superlayer
        }
        return false
    }

    private static func snapshot(_ target: Target, root: CALayer) -> CGImage? {
        let layers = target.layers + target.natives
        guard layers.contains(where: { !$0.isHidden }) else { return nil }
        if let view = target.hostedView, !view.isHidden, view.bounds.width >= 1, view.bounds.height >= 1,
           let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep.cgImage
        }
        return LoomLayerSnapshot.image(of: layers, in: target.frame, relativeTo: root, scale: root.contentsScale)
    }
}

public final class LoomGlideFollower {
    public enum Outcome {
        case installed
        case shifted
        case kept
        case stopped
    }

    private struct Installed {
        weak var layer: CALayer?
        let times: [CFTimeInterval]
        let positions: [CGFloat]
        let base: CGFloat
        let begin: CFTimeInterval
        let span: CFTimeInterval

        func matches(_ times: [CFTimeInterval], _ values: [CGFloat], base: CGFloat) -> Bool {
            guard times.count == self.times.count, values.count == positions.count else { return false }
            for index in times.indices where abs(times[index] - self.times[index]) > 0.000001 || abs(values[index] + base - positions[index]) > 0.001 {
                return false
            }
            return true
        }
    }

    public let key: String
    private let shiftKey: String
    private var installed: [ObjectIdentifier: Installed] = [:]

    public init(key: String) {
        self.key = key
        shiftKey = key + ".shift"
    }

    public var isEmpty: Bool { installed.isEmpty }

    @discardableResult
    public func follow(_ layer: CALayer, path: LoomGlidePath, origin: CGFloat = 0, kinks: [CGFloat], base: CGFloat, position: (CGFloat) -> CGFloat?) -> Outcome {
        let (times, values) = LoomGlideFollow.keyframes(times: path.times, offsets: path.offsets, origin: origin, kinks: kinks, base: base, position: position)
        return follow(layer, times: times, values: values, base: base, content: path.content)
    }

    @discardableResult
    public func follow(_ layer: CALayer, times: [CFTimeInterval], values: [CGFloat], base: CGFloat, content: CALayer) -> Outcome {
        guard let first = times.first, let last = times.last, values.contains(where: { abs($0) > 0.01 }) else {
            stop(layer)
            return .stopped
        }
        let id = ObjectIdentifier(layer)
        if let current = installed[id], current.layer === layer, current.matches(times, values, base: base), layer.animation(forKey: key) != nil {
            let shift = current.base - base
            if shift == 0 {
                if layer.animation(forKey: shiftKey) != nil { layer.removeAnimation(forKey: shiftKey) }
                return .kept
            }
            let offset = CGPoint(x: 0, y: shift)
            let animation = LoomRowMotion.positionAnimation(from: offset, to: offset)
            animation.isAdditive = true
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            animation.beginTime = current.begin
            animation.duration = current.span
            layer.add(animation, forKey: shiftKey)
            return .shifted
        }
        layer.removeAnimation(forKey: shiftKey)
        let span = max(last - first, 1.0 / 240)
        let begin = layer.convertTime(first, from: content)
        if installed.count > 64 { installed = installed.filter { $0.value.layer != nil } }
        installed[id] = Installed(layer: layer, times: times, positions: values.map { $0 + base }, base: base, begin: begin, span: span)
        layer.add(LoomRowMotion.glide(values: values, keyTimes: times.map { NSNumber(value: ($0 - first) / span) }, beginTime: begin, duration: span), forKey: key)
        return .installed
    }

    public func stop(_ layer: CALayer) {
        guard !installed.isEmpty, installed.removeValue(forKey: ObjectIdentifier(layer)) != nil else { return }
        layer.removeAnimation(forKey: key)
        layer.removeAnimation(forKey: shiftKey)
    }

    public func stopAll() {
        guard !installed.isEmpty else { return }
        for entry in installed.values {
            entry.layer?.removeAnimation(forKey: key)
            entry.layer?.removeAnimation(forKey: shiftKey)
        }
        installed.removeAll()
    }

    public func forgetAll() {
        installed.removeAll()
    }
}
