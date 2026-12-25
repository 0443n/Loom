import Foundation

public struct LoomBakedGlassKey: Hashable {
    public let dark: Bool
    public let fill: [CGFloat]
    public let radius: CGFloat
    public let scale: CGFloat
    public let shadow: Bool
    public let border: Bool

    public static let pad: CGFloat = 8
    public static let fillLimit = 64
    public static let shadowDrop: CGFloat = 2
    public static let shadowBlur: CGFloat = 10

    public init(dark: Bool, fill: [CGFloat], radius: CGFloat, scale: CGFloat, shadow: Bool, border: Bool) {
        self.dark = dark
        self.fill = fill
        self.radius = radius
        self.scale = scale
        self.shadow = shadow
        self.border = border
    }

    public init(_ spec: LoomGlassSpecPolicy, fill: [CGFloat], size: CGSize, scale: CGFloat) {
        self.init(dark: spec.dark, fill: fill, radius: Self.radius(spec.radius, in: size), scale: scale, shadow: spec.shadow, border: spec.border)
    }

    public var shadowAlpha: CGFloat { dark ? 0.32 : 0.13 }
    public var rimAlphas: (top: CGFloat, bottom: CGFloat) { dark ? (0.22, 0.06) : (0.9, 0.35) }
    public var hairline: (white: CGFloat, alpha: CGFloat) { dark ? (1, 0.08) : (0, 0.05) }

    public static func radius(_ radius: CGFloat, in size: CGSize) -> CGFloat {
        max(0, min(radius, min(size.width, size.height) / 2)).rounded()
    }

    public var side: CGFloat { 2 * (Self.pad + radius) + 1 }
    public var pixelSize: Int { Int((side * scale).rounded(.up)) }
    public var rect: CGRect {
        let pad = Self.pad
        return CGRect(x: pad, y: pad, width: side - 2 * pad, height: side - 2 * pad)
    }

    public var contentsCenter: CGRect {
        let edge = (Self.pad + radius) / side
        return CGRect(x: edge, y: edge, width: 1 / side, height: 1 / side)
    }

    public static func mix(_ spec: LoomGlassSpecPolicy, tint: [Double]?, card: @autoclosure () -> [Double]?) -> [Double] {
        let color = (tint ?? card()).flatMap { $0.count == 4 ? $0 : nil } ?? [1, 1, 1, 1]
        let base = spec.dark ? [0.17, 0.17, 0.18] : [1, 1, 1], share = tint == nil ? Double(spec.tintAlpha) : color[3]
        return (0..<3).map { base[$0] * (1 - share) + color[$0] * share } + [spec.dark ? 0.94 : 0.97]
    }

    public static func fill(_ spec: LoomGlassSpecPolicy, tint: [Double]?, card: @autoclosure () -> [Double]?) -> [CGFloat] {
        let color = spec.dark && tint == nil ? [0, 0, 0, 0.12 + Double(spec.tintAlpha) * 0.6] : mix(spec, tint: tint, card: card())
        return color.map { CGFloat(($0 * 255).rounded() / 255) }
    }
}
