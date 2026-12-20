import AppKit
import QuartzCore
import LoomCore

final class LoomRippleLayer: CALayer {
    static let growDuration: CFTimeInterval = 0.65
    static let fadeDuration: CFTimeInterval = 0.2
    static let growCurve = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)

    let wave = CAShapeLayer()

    override func action(forKey event: String) -> CAAction? { nil }

    static func radius(from point: CGPoint, in bounds: CGRect) -> CGFloat {
        let corners = [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
                       CGPoint(x: bounds.minX, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY)]
        return corners.map { hypot($0.x - point.x, $0.y - point.y) }.max() ?? 0
    }

    static func grow(in host: CALayer, at point: CGPoint, color: CGColor) -> LoomRippleLayer? {
        let bounds = host.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let radius = max(1, LoomRippleLayer.radius(from: point, in: bounds))
        let ripple = LoomRippleLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ripple.frame = bounds
        ripple.cornerRadius = host.cornerRadius
        ripple.maskedCorners = host.maskedCorners
        ripple.masksToBounds = true
        ripple.wave.frame = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        ripple.wave.path = CGPath(ellipseIn: ripple.wave.bounds, transform: nil)
        ripple.wave.fillColor = color
        ripple.addSublayer(ripple.wave)
        let layers = host.sublayers ?? []
        let index = layers.firstIndex { !Renderer.isUnderlay($0) } ?? layers.count
        host.insertSublayer(ripple, at: UInt32(index))
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.0
        grow.toValue = 1.0
        grow.duration = growDuration
        grow.timingFunction = growCurve
        ripple.wave.add(grow, forKey: "grow")
        CATransaction.commit()
        return ripple
    }

    func fade() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = presentation()?.opacity ?? opacity
        fade.toValue = 0.0
        fade.duration = LoomRippleLayer.fadeDuration
        opacity = 0
        add(fade, forKey: "fade")
        CATransaction.commit()
    }
}

extension LoomView {
    func beginRipple(_ e: Element, at p: CGPoint) {
        endRipple()
        guard let ref = e.style.ripple ?? (e.defaultFeedback ? .token("track") : nil), !e.style.disabled, let host = e.renderObject as? CALayer,
              let color = renderer.theme.colorOrNil(ref) else { return }
        activeRipple = LoomRippleLayer.grow(in: host, at: host.convert(p, from: content), color: color)
    }

    func endRipple() {
        guard let ripple = activeRipple else { return }
        activeRipple = nil
        ripple.fade()
    }
}
