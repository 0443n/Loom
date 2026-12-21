import Foundation

extension LoomTransform3D {
    public func projectedBounds(of rect: CGRect, depth: CGFloat = 0) -> CGRect? {
        let x0 = rect.origin.x, y0 = rect.origin.y
        let x1 = x0 + rect.size.width, y1 = y0 + rect.size.height
        guard x0.isFinite, y0.isFinite, x1.isFinite, y1.isFinite, depth.isFinite else { return nil }

        var minX = CGFloat.infinity, minY = CGFloat.infinity
        var maxX = -CGFloat.infinity, maxY = -CGFloat.infinity
        for (x, y) in [(x0, y0), (x1, y0), (x0, y1), (x1, y1)] {
            let w = x * m14 + y * m24 + depth * m34 + m44
            guard w.isFinite, w > 0 else { return nil }
            let px = (x * m11 + y * m21 + depth * m31 + m41) / w
            let py = (x * m12 + y * m22 + depth * m32 + m42) / w
            guard px.isFinite, py.isFinite else { return nil }
            minX = min(minX, px); maxX = max(maxX, px)
            minY = min(minY, py); maxY = max(maxY, py)
        }

        let width = maxX - minX, height = maxY - minY
        guard width.isFinite, height.isFinite else { return nil }
        return CGRect(x: minX, y: minY, width: width, height: height)
    }
}
