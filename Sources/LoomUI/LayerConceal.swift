import QuartzCore

public enum LoomLayerConceal {
    public static func hide(_ layers: [CALayer], key: String, safety: CFTimeInterval? = nil) {
        guard !layers.isEmpty else { return }
        let hide = CABasicAnimation(keyPath: "opacity")
        hide.fromValue = 0
        hide.toValue = 0
        if let safety {
            hide.duration = safety
            hide.timingFunction = CAMediaTimingFunction(name: .linear)
            hide.fillMode = .removed
        } else {
            hide.duration = 1
            hide.isRemovedOnCompletion = false
            hide.fillMode = .both
        }
        for layer in layers {
            layer.add(hide, forKey: key)
        }
    }

    public static func show(_ layers: [CALayer], key: String) {
        for layer in layers {
            layer.removeAnimation(forKey: key)
        }
    }
}
