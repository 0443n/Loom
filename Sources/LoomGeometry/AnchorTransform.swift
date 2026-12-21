import Foundation

extension LoomTransform3D {
    public static func anchorPoint(_ anchor: CGPoint, in bounds: CGRect) -> CGPoint {
        CGPoint(
            x: bounds.origin.x + anchor.x * bounds.size.width,
            y: bounds.origin.y + anchor.y * bounds.size.height
        )
    }

    public func anchored(at anchor: CGPoint, anchorZ: CGFloat = 0, in bounds: CGRect) -> LoomTransform3D {
        let pivot = LoomTransform3D.anchorPoint(anchor, in: bounds)
        let toPivot = LoomTransform3D.identity.translatedBy(x: -pivot.x, y: -pivot.y, z: -anchorZ)
        let fromPivot = LoomTransform3D.identity.translatedBy(x: pivot.x, y: pivot.y, z: anchorZ)
        return toPivot.concatenating(self).concatenating(fromPivot)
    }
}
