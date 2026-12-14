import AppKit
import LoomGeometry
import QuartzCore

public final class LoomGlassLensLayerStack {
    public static let renderOutset = LoomGlassLensFilterConfiguration.renderOutset

    public let backdrop: CALayer
    public let surface = CALayer()
    public let unlensedContent = CALayer()
    private let background: CALayer
    public let content = CALayer()
    private let foreground: CALayer
    private let highlight: CALayer
    private let contentMask = CAShapeLayer()
    private let backdropField: CALayer
    private let backgroundField: CALayer
    private let contentField: CALayer
    private let foregroundField: CALayer

    public init?(
        makeLayer: (String) -> CALayer,
        makeEffect: (String) -> NSObject,
        makeFilter: (String, Set<String>) -> NSObject?,
        hasSetter: (NSObject, String) -> Bool,
        highlightMatrix: () -> NSValue,
        white: CGColor,
        clear: CGColor,
        black: CGColor
    ) {
        guard let backgroundFilter = makeFilter("glassBackground", LoomGlassLensFilterConfiguration.requiredBackgroundInputs),
              let foregroundFilter = makeFilter("glassForeground", LoomGlassLensFilterConfiguration.foregroundInputs),
              let highlightFilter = makeFilter("vibrantColorMatrix", ["inputColorMatrix", "inputClamp"]),
              let backdropDisplacement = makeFilter("displacementMap", ["inputAmount", "inputSourceSublayerName"]),
              let contentDisplacement = makeFilter("displacementMap", ["inputAmount", "inputSourceSublayerName"]) else {
            return nil
        }
        backdrop = makeLayer("CABackdropLayer")
        background = makeLayer("CABackdropLayer")
        foreground = makeLayer("CABackdropLayer")
        let backdropEffect = makeEffect("CASDFGlassDisplacementEffect")
        let contentEffect = makeEffect("CASDFGlassDisplacementEffect")
        for effect in [backdropEffect, contentEffect] {
            effect.setValue(1.0, forKey: "curvature")
            effect.setValue(0.0, forKey: "angle")
            effect.setValue(0.0, forKey: "maskOffset")
        }
        func shape(effect: NSObject, name: String) -> CALayer {
            let field = makeLayer("CASDFLayer")
            field.name = name
            field.frame = .zero
            field.setValue(effect, forKey: "effect")
            field.setValue(0.0, forKey: "smoothness")
            let element = makeLayer("CASDFElementLayer")
            element.frame = field.bounds
            element.cornerRadius = 0
            element.setValue("bounds", forKey: "mode")
            element.setValue("union", forKey: "operation")
            field.addSublayer(element)
            return field
        }
        backdropField = shape(effect: backdropEffect, name: "lensBackdropField")
        contentField = shape(effect: contentEffect, name: "lensContentField")
        func output() -> NSObject {
            let effect = makeEffect("CASDFOutputEffect")
            effect.setValue(-10000.0, forKey: "minimum")
            effect.setValue(Self.renderOutset, forKey: "maximum")
            return effect
        }
        backgroundField = shape(effect: output(), name: "lensBackgroundField")
        foregroundField = shape(effect: output(), name: "lensForegroundField")
        let highlightEffect = makeEffect("CASDFKeyFillHighlightEffect")
        highlightEffect.setValue(white, forKey: "keyColor")
        highlightEffect.setValue(white, forKey: "fillColor")
        for (key, value) in LoomGlassLensFilterConfiguration.highlightDefaults {
            if hasSetter(highlightEffect, key) { highlightEffect.setValue(value, forKey: key) }
        }
        highlight = shape(effect: highlightEffect, name: "lensHighlight")
        highlightFilter.setValue(highlightMatrix(), forKey: "inputColorMatrix")
        highlightFilter.setValue(1.0, forKey: "inputClamp")
        highlight.filters = [highlightFilter]
        for (filter, name, field) in [
            (backgroundFilter, "lensBackground", backgroundField),
            (foregroundFilter, "lensForeground", foregroundField),
            (backdropDisplacement, "lensBackdrop", backdropField),
            (contentDisplacement, "lensContent", contentField),
        ] {
            filter.setValue(name, forKey: "name")
            filter.setValue(field.name!, forKey: "inputSourceSublayerName")
        }
        let backgroundKeys = Set(backgroundFilter.value(forKey: "inputKeys") as? [String] ?? [])
        func setBackground(_ value: Any, forKey key: String) {
            if backgroundKeys.contains(key) { backgroundFilter.setValue(value, forKey: key) }
        }
        for key in LoomGlassLensFilterConfiguration.backgroundZeroInputs {
            setBackground(0.0, forKey: key)
        }
        for key in LoomGlassLensFilterConfiguration.backgroundUnitInputs {
            setBackground(1.0, forKey: key)
        }
        setBackground(clear, forKey: "inputFaceColorMatrixFillColor")
        setBackground(black, forKey: "inputShadowColorMatrixFillColor")
        setBackground(NSValue(size: NSSize(width: 0, height: 7)), forKey: "inputShadowOffset")
        for (key, value) in LoomGlassLensFilterConfiguration.backgroundDefaults {
            setBackground(value, forKey: key)
        }
        for (key, value) in LoomGlassLensFilterConfiguration.foregroundDefaults {
            foregroundFilter.setValue(value, forKey: key)
        }
        backdropDisplacement.setValue(0.0, forKey: "inputAmount")
        contentDisplacement.setValue(0.0, forKey: "inputAmount")
        backdrop.filters = [backdropDisplacement]
        background.filters = [backgroundFilter]
        content.filters = [contentDisplacement]
        foreground.filters = [foregroundFilter]
        backdrop.addSublayer(backdropField)
        background.addSublayer(backgroundField)
        content.addSublayer(contentField)
        foreground.addSublayer(foregroundField)
        contentField.zPosition = -1
        unlensedContent.name = "lensUnlensedContent"
        for layer in [surface, content, contentMask, unlensedContent] {
            layer.anchorPoint = .zero
            layer.masksToBounds = false
        }
        content.mask = contentMask
        contentMask.fillColor = black
        for layer in [background, content, foreground, highlight] { surface.addSublayer(layer) }
    }

    public func update(frame: CGRect, progress: CGFloat, canvasSize: CGSize, scale: CGFloat, animation: LoomGlassLensAnimation) {
        let radius = frame.height / 2
        let bounds = CGRect(origin: .zero, size: frame.size)
        let fieldBounds = bounds.insetBy(dx: -Self.renderOutset, dy: -Self.renderOutset)
        unlensedContent.frame = CGRect(origin: .zero, size: canvasSize)
        animation.frame(backdrop, frame.insetBy(dx: -Self.renderOutset, dy: -Self.renderOutset), boundsOrigin: fieldBounds.origin)
        animation.frame(surface, frame)
        for layer in [backdrop, background, foreground, highlight] {
            animation.update(layer, key: "opacity", value: Float(progress))
        }
        for layer in [content, contentMask] {
            animation.frame(layer, bounds)
            layer.contentsScale = scale
        }
        for layer in [background, foreground] {
            animation.frame(layer, fieldBounds, boundsOrigin: fieldBounds.origin)
            layer.contentsScale = scale
        }
        for field in [backdropField, backgroundField, contentField, foregroundField, highlight] {
            animation.frame(field, fieldBounds, boundsOrigin: fieldBounds.origin)
            field.contentsScale = scale
            if let shape = field.sublayers?.first {
                animation.frame(shape, bounds)
                animation.update(shape, key: "cornerRadius", value: radius)
                shape.contentsScale = scale
            }
        }
        for layer in [backdrop, background, foreground] { layer.setValue(scale, forKey: "scale") }
        animation.update(contentMask, key: "path", value: CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        animation.update(backdrop, key: "filters.lensBackdrop.inputAmount", value: 9 * progress)
        animation.update(backdropField, key: "effect.height", value: canvasSize.height * 0.75)
        animation.update(background, key: "filters.lensBackground.inputInnerRefractionAmount", value: -0.3 * radius)
        animation.update(background, key: "filters.lensBackground.inputInnerRefractionHeight", value: 0.2 * radius)
        animation.update(background, key: "filters.lensBackground.inputShadowAmount", value: 0.5 * radius)
        animation.update(content, key: "filters.lensContent.inputAmount", value: -0.4 * radius * progress)
        animation.update(contentField, key: "effect.height", value: 0.32 * radius)
        animation.update(foreground, key: "filters.lensForeground.inputAberrationAmount", value: frame.height / 19)
        animation.update(foreground, key: "filters.lensForeground.inputAberrationOffset", value: radius / 0.9)
        animation.update(foreground, key: "filters.lensForeground.inputEdgeStart", value: -0.4 * radius)
    }
}
