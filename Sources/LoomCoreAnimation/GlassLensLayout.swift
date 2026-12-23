import Foundation
import LoomGeometry

package struct LoomGlassLensLayout {
    package let surfaceFrame: LoomRect
    package let backdropFrame: LoomRect
    package let unlensedContentFrame: LoomRect
    package let contentBounds: LoomRect
    package let fieldBounds: LoomRect
    package let scale: CGFloat
    package let opacity: Float
    package let cornerRadius: CGFloat
    package let backdropDisplacement: CGFloat
    package let backdropEffectHeight: CGFloat
    package let innerRefractionAmount: CGFloat
    package let innerRefractionHeight: CGFloat
    package let shadowAmount: CGFloat
    package let contentDisplacement: CGFloat
    package let contentEffectHeight: CGFloat
    package let aberrationAmount: CGFloat
    package let aberrationOffset: CGFloat
    package let edgeStart: CGFloat

    package init(frame: LoomRect, progress: CGFloat, canvasSize: LoomSize, scale: CGFloat, renderOutset: CGFloat) {
        let radius = frame.height / 2
        let bounds = LoomRect(size: frame.size)
        surfaceFrame = frame
        backdropFrame = frame.insetBy(dx: -renderOutset, dy: -renderOutset)
        unlensedContentFrame = LoomRect(size: canvasSize)
        contentBounds = bounds
        fieldBounds = bounds.insetBy(dx: -renderOutset, dy: -renderOutset)
        self.scale = scale
        opacity = Float(progress)
        cornerRadius = radius
        backdropDisplacement = 9 * progress
        backdropEffectHeight = canvasSize.height * 0.75
        innerRefractionAmount = -0.3 * radius
        innerRefractionHeight = 0.2 * radius
        shadowAmount = 0.5 * radius
        contentDisplacement = -0.4 * radius * progress
        contentEffectHeight = 0.32 * radius
        aberrationAmount = frame.height / 19
        aberrationOffset = radius / 0.9
        edgeStart = -0.4 * radius
    }
}
