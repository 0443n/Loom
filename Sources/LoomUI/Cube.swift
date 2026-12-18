import AppKit
import LoomCore

struct LoomCubeState {
    var progress: CGFloat
    var direction: CGFloat
    var settle: Bool
    var box: CGRect?

    init?(_ v: Value) {
        guard case let .record(r) = v else { return nil }
        progress = CGFloat(max(0, min(1, r["progress"]?.asDouble ?? 0)))
        direction = r["direction"]?.text == "left" ? -1 : 1
        settle = r["settle"]?.isTruthy ?? false
        if case let .list(b)? = r["box"], b.count == 4, let x = b[0].asDouble, let y = b[1].asDouble, let w = b[2].asDouble, let h = b[3].asDouble, w > 0, h > 0 {
            box = CGRect(x: x, y: y, width: w, height: h)
        }
    }

    func faceOpacity(_ index: Int, at progress: CGFloat) -> Float {
        Float(index == 0 ? 1 - progress : progress)
    }

    func transform(face index: Int, at progress: CGFloat, in box: CGRect) -> CATransform3D {
        let local = CATransform3DConcat(Renderer.cubeFaceTransform(index: index, width: box.width, direction: direction),
                                        Renderer.cubeSublayerTransform(progress: progress, direction: direction, half: box.width / 2))
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-box.midX, -box.midY, 0), local), CATransform3DMakeTranslation(box.midX, box.midY, 0))
    }
}

extension Renderer {
    static let cubeSettleCurve = CAMediaTimingFunction(name: .easeInEaseOut)
    static let cubeFadeCurve = CAMediaTimingFunction(name: .easeOut)
    static let cubePerspective: CATransform3D = {
        var t = CATransform3DIdentity
        t.m34 = 1.0 / -3500
        return t
    }()

    static func cubeFaceTransform(index: Int, width: CGFloat, direction: CGFloat) -> CATransform3D {
        guard index == 1 else { return CATransform3DIdentity }
        var t = CATransform3DMakeTranslation(0, 0, 0)
        if direction > 0 {
            t = CATransform3DTranslate(t, -width, 0, 0)
            t = CATransform3DRotate(t, -.pi / 2, 0, 1, 0)
        } else {
            t = CATransform3DRotate(t, .pi / 2, 0, 1, 0)
            t = CATransform3DTranslate(t, width, 0, 0)
        }
        let d = width / 2
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-d, 0, 0), t), CATransform3DMakeTranslation(d, 0, 0))
    }

    static func cubeSublayerTransform(progress: CGFloat, direction: CGFloat, half: CGFloat) -> CATransform3D {
        let rotation = CATransform3DMakeRotation(direction * (.pi / 2) * progress, 0, 1, 0)
        let translation = CATransform3DMakeTranslation(direction * half * progress, 0, -half * progress)
        return CATransform3DConcat(CATransform3DConcat(rotation, translation), Renderer.cubePerspective)
    }

    static func cubePivoted(_ t: CATransform3D, dx: CGFloat, dy: CGFloat) -> CATransform3D {
        guard dx != 0 || dy != 0 else { return t }
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0), t), CATransform3DMakeTranslation(dx, dy, 0))
    }

    private static func cubeBoxOffset(_ state: LoomCubeState, center: CGPoint) -> CGVector {
        guard let box = state.box else { return .zero }
        return CGVector(dx: box.midX - center.x, dy: box.midY - center.y)
    }

    func applyCube(_ e: Element, _ l: LoomLayer) {
        let id = ObjectIdentifier(l)
        let previous = cubes[id]
        guard let state = LoomCubeState(e.style.cube) else {
            if previous != nil {
                endCube(l)
                for c in e.children.prefix(2) {
                    guard let face = c.renderObject as? LoomLayer else { continue }
                    face.transform = CATransform3DIdentity
                    face.opacity = Float(c.style.opacity)
                    face.isDoubleSided = !c.style.hidesBackface
                }
            }
            return
        }
        let half = (state.box?.width ?? l.bounds.width) / 2
        let offset = Renderer.cubeBoxOffset(state, center: CGPoint(x: l.bounds.midX, y: l.bounds.midY))
        let settling = state.settle && previous != nil && previous != state.progress && (state.progress == 0 || state.progress == 1)
        let sublayer = Renderer.cubePivoted(Renderer.cubeSublayerTransform(progress: state.progress, direction: state.direction, half: half), dx: offset.dx, dy: offset.dy)
        if !CATransform3DEqualToTransform(l.sublayerTransform, sublayer) { l.sublayerTransform = sublayer }
        if settling {
            let from = previous ?? 0
            cubeSettles[id] = from
            let start = Renderer.cubePivoted(Renderer.cubeSublayerTransform(progress: from, direction: state.direction, half: half), dx: offset.dx, dy: offset.dy)
            let settle = CABasicAnimation(keyPath: "sublayerTransform")
            settle.fromValue = NSValue(caTransform3D: start)
            settle.toValue = NSValue(caTransform3D: sublayer)
            settle.duration = 0.25
            settle.timingFunction = Renderer.cubeSettleCurve
            l.add(settle, forKey: "cube")
        } else if !state.settle {
            l.removeAnimation(forKey: "cube")
        }
        cubes[id] = state.progress
        for (i, c) in e.children.prefix(2).enumerated() {
            if let face = c.renderObject as? LoomLayer { applyCubeFace(index: i, face, state, animated: settling, from: previous) }
        }
    }

    func endCube(_ l: LoomLayer) {
        cubes[ObjectIdentifier(l)] = nil
        l.removeAnimation(forKey: "cube")
        l.sublayerTransform = CATransform3DIdentity
    }

    func applyCubeFace(_ e: Element, _ l: LoomLayer) {
        guard let p = e.parent, let state = LoomCubeState(p.style.cube), let i = p.children.prefix(2).firstIndex(where: { $0 === e }) else { return }
        applyCubeFace(index: i, l, state, animated: false, from: nil)
    }

    private func applyCubeFace(index: Int, _ l: LoomLayer, _ state: LoomCubeState, animated: Bool, from previous: CGFloat?) {
        if l.isDoubleSided { l.isDoubleSided = false }
        let offset = Renderer.cubeBoxOffset(state, center: l.position)
        let t = Renderer.cubePivoted(Renderer.cubeFaceTransform(index: index, width: state.box?.width ?? l.bounds.width, direction: state.direction), dx: offset.dx, dy: offset.dy)
        let opacity = state.faceOpacity(index, at: state.progress)
        if !CATransform3DEqualToTransform(l.transform, t) { l.transform = t }
        let from = previous.map { state.faceOpacity(index, at: $0) } ?? opacity
        if l.modelOpacity != opacity { l.opacity = opacity }
        if animated, from != opacity {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = from
            fade.toValue = opacity
            fade.duration = 0.25
            fade.timingFunction = Renderer.cubeFadeCurve
            l.add(fade, forKey: "cubeFade")
        }
    }
}
