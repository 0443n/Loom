import AppKit

extension LoomView {
    public static let viewportSlidePrefix = "loom.viewportSlide."

    public func slideViewport(by offset: CGFloat, duration: Double, timing: CAMediaTimingFunction) {
        guard offset != 0, let layer else { return }
        let start = CACurrentMediaTime()
        let animation = LoomRowMotion.slide(from: CGPoint(x: 0, y: offset), duration: duration, timing: timing)
        animation.beginTime = layer.convertTime(start, from: nil)
        layer.add(animation, forKey: Self.viewportSlidePrefix + String(start))
        for follower in viewportFollowers.allObjects {
            copyViewportSlides(to: follower)
        }
    }

    public func followViewportSlides(_ follower: NSView) {
        viewportFollowers.add(follower)
        copyViewportSlides(to: follower)
    }

    public func stopFollowingViewportSlides(_ follower: NSView) {
        viewportFollowers.remove(follower)
    }

    private func copyViewportSlides(to follower: NSView) {
        guard let source = layer, let destination = follower.layer else { return }
        for key in source.animationKeys() ?? [] where key.hasPrefix(Self.viewportSlidePrefix) {
            guard destination.animation(forKey: key) == nil, let animation = source.animation(forKey: key)?.copy() as? CAAnimation else { continue }
            animation.beginTime = destination.convertTime(animation.beginTime, from: source)
            destination.add(animation, forKey: key)
        }
    }
}
