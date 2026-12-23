import CLoomHost
import Foundation
import LoomCore

enum GlassBackend: String {
    case gpui, flat
}

enum GlassSetting {
    static var requested: GlassBackend?
    static var environment = ProcessInfo.processInfo.environment["LOOM_GLASS"].flatMap(GlassBackend.init)
    static var supported: () -> Bool = { loom_glass_supported() }

    static var wanted: GlassBackend { requested ?? environment ?? .gpui }
    static var active: GlassBackend { wanted == .gpui && supported() ? .gpui : .flat }

    static var summary: String {
        wanted == active ? "glass: \(active.rawValue)" : "glass: \(active.rawValue), this renderer has no effects for \(wanted.rawValue)"
    }

    private static var reported: String?

    static func report() {
        guard Log.verbose, summary != reported else { return }
        reported = summary
        Log.warn(summary)
    }
}

enum GlassHost {
    static var size = CGSize.zero
    static var scale = 2.0
    static var capturing = false
}

struct GlassLook: Equatable {
    var dark = false
    var clear = false
    var keyWindow = true
    var interacting = false
    var tint: [Double]?
    var radius = 16.0
    var clip = false
    var contentLensing = false

    static func appearance(_ value: Value, _ palette: Palette) -> Bool {
        switch value.fields?["appearance"]?.text {
        case "dark": return true
        case "light": return false
        case "chrome":
            let ink = palette.ink(.token("background"), "background")
            return 0.2126 * ink.r + 0.7152 * ink.g + 0.0722 * ink.b < 0.5
        default: return palette.isDark
        }
    }

    static func isGlass(_ value: Value) -> Bool {
        guard let fields = value.fields else { return false }
        return fields["material"]?.text == "glass" && fields["look"]?.text != "baked"
    }

    static func interactive(_ e: Element) -> Bool {
        isGlass(e.style.backdrop) && e.style.backdrop.fields?["interactive"]?.isTruthy == true
    }

    static func of(_ e: Element, _ palette: Palette, keyWindow: Bool, pressed: Bool) -> GlassLook? {
        let value = e.style.backdrop
        guard isGlass(value), let fields = value.fields else { return nil }
        var look = GlassLook()
        look.dark = appearance(value, palette)
        look.clear = fields["style"]?.text == "clear"
        look.keyWindow = keyWindow
        look.interacting = pressed && interactive(e)
        if let named = fields["tint"], named != .null {
            var tint: Ink
            if let parts = named.asList, parts.count == 3 || parts.count == 4 {
                let c = parts.map { max(0, min(1, $0.asDouble ?? 0)) }
                tint = Ink(c[0], c[1], c[2], c.count == 4 ? c[3] : 1)
            } else {
                tint = palette.ink(ColorRef(named), "card")
            }
            if let alpha = fields["tintAlpha"]?.asDouble { tint.a = max(0, min(1, alpha)) }
            look.tint = [tint.r, tint.g, tint.b, tint.a]
        }
        look.radius = (fields["radius"] ?? fields["cornerRadius"])?.asDouble ?? (e.style.cornerRadius > 0 ? Double(e.style.cornerRadius) : 16)
        look.clip = fields["clip"]?.isTruthy ?? false
        look.contentLensing = fields["contentLensing"]?.isTruthy ?? false
        return look
    }

    var numbers: [Double] {
        [dark, clear, keyWindow, interacting, clip, contentLensing].map { $0 ? 1 : 0 } + [radius] + (tint ?? [-1])
    }

    func recipe(smoothness: Double) -> MetalGlassRecipe {
        MetalGlassRecipe(dark: dark, style: clear ? .clear : .regular, keyWindow: keyWindow, interacting: interacting,
                         tint: tint.map { MetalGlassTintRule.tint(color: $0, dark: dark, clear: clear, keyWindow: keyWindow) }, smoothness: smoothness)
    }
}
