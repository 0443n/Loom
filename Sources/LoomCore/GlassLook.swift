import LoomGeometry

public struct MetalGlassLook: Equatable {
    public var dark = false
    public var clear = false
    public var keyWindow = true
    public var interacting = false
    public var tint: [Double]?
    public var radius: CGFloat = 16
    public var clip = false
    public var contentLensing = false

    public init() {}

    public init(_ backdrop: Value, cornerRadius: CGFloat, dark: Bool, keyWindow: Bool, interacting: Bool, tint color: (Value, Double?) -> [Double]?) {
        self.dark = dark
        self.keyWindow = keyWindow
        self.interacting = interacting
        if cornerRadius > 0 { radius = cornerRadius }
        guard case let .record(fields) = backdrop else { return }
        clear = fields["style"]?.text == "clear"
        if let named = fields["tint"], named != .null { tint = color(named, fields["tintAlpha"]?.asDouble) }
        if let own = fields["radius"]?.asDouble ?? fields["cornerRadius"]?.asDouble { radius = CGFloat(own) }
        clip = fields["clip"]?.isTruthy ?? false
        contentLensing = fields["contentLensing"]?.isTruthy ?? false
    }

    public mutating func applyBaseTint(_ backdrop: Value, _ color: (_ appearance: String?) -> [Double]?) {
        guard tint == nil, !clear else { return }
        let fields: LoomRecord?
        if case let .record(own) = backdrop { fields = own } else { fields = nil }
        guard var base = color(fields?["appearance"]?.text), base.count == 4 else { return }
        base[3] = fields?["tintAlpha"]?.asDouble ?? 0.3
        tint = base
    }

    public static func isDark(_ backdrop: Value, darkTheme: Bool, backgroundLightness: () -> Double) -> Bool {
        guard case let .record(fields) = backdrop else { return darkTheme }
        switch fields["appearance"]?.text {
        case "dark": return true
        case "light": return false
        case "chrome": return backgroundLightness() < 0.5
        default: return darkTheme
        }
    }

    public func recipe(smoothness: Double) -> MetalGlassRecipe {
        MetalGlassRecipe(dark: dark, style: clear ? .clear : .regular, keyWindow: keyWindow, interacting: interacting,
                         tint: tint.map { MetalGlassTintRule.tint(color: $0, dark: dark, clear: clear, keyWindow: keyWindow) }, smoothness: smoothness)
    }
}
