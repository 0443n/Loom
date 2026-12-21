import AppKit
import LoomCore

public enum LoomWallpaperMode: Equatable {
    case color(CGColor)
    case gradient([CGColor], rotation: CGFloat)
    case pattern(CGImage, size: CGSize, colors: [CGColor], intensity: CGFloat, rotation: CGFloat)

    public static func == (a: LoomWallpaperMode, b: LoomWallpaperMode) -> Bool {
        switch (a, b) {
        case let (.color(x), .color(y)): return x == y
        case let (.gradient(x, r1), .gradient(y, r2)): return x == y && r1 == r2
        case let (.pattern(i1, s1, c1, n1, r1), .pattern(i2, s2, c2, n2, r2)): return i1 === i2 && s1 == s2 && c1 == c2 && n1 == n2 && r1 == r2
        default: return false
        }
    }
}

public struct LoomColorFilter: Hashable {
    public let saturation: Double
    public let tint: UInt32?

    public init(saturation: Double = 1, tint: UInt32? = nil) {
        self.saturation = saturation.isFinite ? max(0, min(1, saturation)) : 1
        self.tint = tint.map { $0 & 0xffffff }
    }

    public var isIdentity: Bool { saturation >= 1 && tint == nil }

    public var matrix: [[Double]] {
        let luma: [Double] = [0.299, 0.587, 0.114]
        var scale: [Double] = [1, 1, 1]
        if let tint {
            scale = [Double((tint >> 16) & 0xff) / 255, Double((tint >> 8) & 0xff) / 255, Double(tint & 0xff) / 255]
        }
        var rows: [[Double]] = []
        for output in 0..<3 {
            var row: [Double] = []
            for input in 0..<3 {
                let own: Double = output == input ? saturation : 0
                row.append((own + (1 - saturation) * luma[input]) * scale[output])
            }
            rows.append(row)
        }
        return rows
    }

    public func apply(_ color: CGColor) -> CGColor {
        guard !isIdentity, let c = LoomTheme.srgbComponents(color) else { return color }
        let rgb = matrix.map { row in min(1, max(0, row[0] * c[0] + row[1] * c[1] + row[2] * c[2])) }
        return CGColor.loomSRGB(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: CGFloat(c[3]))
    }
}

public typealias FontSize = CGFloat

public extension FontSize {
    static let small: CGFloat = 11.0
    static let short: CGFloat = 12.0
    static let text: CGFloat = 13.0
    static let title: CGFloat = 14.0
    static let header: CGFloat = 15.0
    static let huge: CGFloat = 18.0
}

public extension NSFont {
    static func themed(_ size: FontSize, weight: NSFont.Weight, italic: Bool = false) -> NSFont { LoomFontFamily.current.font(size, weight: weight, italic: italic) }
    static func normal(_ size: FontSize) -> NSFont { LoomFontFamily.current.normal(size) }
    static func normalMonospaced(_ size: FontSize) -> NSFont { LoomFontFamily.monospaced.font(size, weight: .regular) }
    static func light(_ size: FontSize) -> NSFont { LoomFontFamily.current.font(size, weight: .light) }
    static func italic(_ size: FontSize) -> NSFont { LoomFontFamily.current.font(size, weight: .regular, italic: true) }
    static func boldItalic(_ size: FontSize) -> NSFont { LoomFontFamily.current.font(size, weight: .medium, italic: true) }
    static func italicMonospace(_ size: FontSize) -> NSFont { LoomFontFamily.monospaced.font(size, weight: .regular, italic: true) }
    static func semiboldItalicMonospace(_ size: FontSize) -> NSFont { LoomFontFamily.monospaced.font(size, weight: .semibold, italic: true) }
    static func semiboldMonospace(_ size: FontSize) -> NSFont { LoomFontFamily.monospaced.font(size, weight: .semibold) }
    static func avatar(_ size: FontSize) -> NSFont {
        if #available(macOS 10.15, *) { return LoomFontFamily.rounded.font(size, weight: .bold) }
        return NSFont(name: ".SFCompactRounded-Semibold", size: size) ?? .systemFont(ofSize: size, weight: .heavy)
    }
    static func digits(_ size: FontSize, weight: NSFont.Weight = .regular) -> NSFont { LoomFontFamily.current.digits(size, weight: weight) }
    static func serif(_ size: FontSize, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        LoomFontFamily.serif.font(size, weight: weight, italic: italic)
    }
    static func medium(_ size: FontSize) -> NSFont { LoomFontFamily.current.medium(size) }
    static func semibold(_ size: FontSize) -> NSFont { LoomFontFamily.current.bold(size) }
    static func bold(_ size: FontSize) -> NSFont { LoomFontFamily.current.bold(size) }
    static func code(_ size: FontSize) -> NSFont { LoomFontFamily.monospaced.font(size, weight: .medium) }
}

public struct LoomFontFamily: Hashable {
    public let id: String
    private let text: (CGFloat, NSFont.Weight, Bool) -> NSFont
    private let tabular: ((CGFloat, NSFont.Weight) -> NSFont)?

    public init(id: String, font: @escaping (_ size: CGFloat, _ weight: NSFont.Weight, _ italic: Bool) -> NSFont,
                digits: ((_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont)? = nil) {
        self.id = id
        self.text = font
        self.tabular = digits
    }

    public static let system = LoomFontFamily(id: "system", font: { size, weight, italic in
        styled(.systemFont(ofSize: size, weight: weight), italic: italic)
    }, digits: { .monospacedDigitSystemFont(ofSize: $0, weight: $1) })

    public static let rounded = designed("rounded")
    public static let serif = designed("serif")
    public static let monospaced = designed("monospaced")

    private static func designed(_ design: String) -> Self {
        Self(id: design, font: { size, weight, italic in
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if design == "monospaced" {
                if #available(macOS 10.15, *) {
                    return styled(.monospacedSystemFont(ofSize: size, weight: weight), italic: italic)
                }
                return styled(NSFont(name: weight >= .semibold ? "Menlo-Bold" : "Menlo-Regular", size: size) ?? base, italic: italic)
            }
            let face = styled(LoomTheme.font(base, design: design, size: size), italic: italic)
            return italic && !face.fontDescriptor.symbolicTraits.contains(.italic) ? styled(base, italic: true) : face
        })
    }

    private static func styled(_ font: NSFont, italic: Bool) -> NSFont {
        guard italic else { return font }
        let descriptor = font.fontDescriptor
        return NSFont(descriptor: descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)), size: font.pointSize) ?? font
    }

    public init(id: String, postScriptName: String, styles: [(NSFont.Weight, String)]) {
        self.init(id: id, font: { size, weight, italic in
            let face = styles.last(where: { $0.0 <= weight })?.1 ?? "Regular"
            let suffix = italic ? (face == "Regular" ? "" : face) + "Italic" : face
            let name = suffix.isEmpty ? postScriptName : postScriptName + "-" + suffix
            return NSFont(name: name, size: size) ?? Self.system.font(size, weight: weight, italic: italic)
        })
    }

    public func font(_ size: CGFloat, weight: NSFont.Weight, italic: Bool = false) -> NSFont {
        text(size, weight, italic)
    }

    public func normal(_ size: CGFloat) -> NSFont { font(size, weight: .regular) }
    public func medium(_ size: CGFloat) -> NSFont { font(size, weight: .medium) }
    public func bold(_ size: CGFloat) -> NSFont { font(size, weight: .semibold) }

    private static let currentLock = NSLock()
    private static var storedCurrent = LoomFontFamily.system

    public static var current: LoomFontFamily {
        get {
            currentLock.lock()
            defer { currentLock.unlock() }
            return storedCurrent
        }
        set {
            currentLock.lock()
            storedCurrent = newValue
            currentLock.unlock()
        }
    }

    public func digits(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
        tabular?(size, weight) ?? LoomTheme.font(text(size, weight, false), features: "tnum", size: size)
    }

    public static func == (lhs: LoomFontFamily, rhs: LoomFontFamily) -> Bool { lhs.id == rhs.id }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

public struct LoomTheme {
    public var colors: [String: CGColor] {
        didSet { refreshIdentity() }
    }
    public var fontSizes: [String: (CGFloat, String)] {
        didSet { refreshIdentity() }
    }
    public var nativeFonts: [String: NSFont] = [:] {
        didSet { refreshIdentity() }
    }
    public var fontFamily: LoomFontFamily? {
        didSet { refreshIdentity() }
    }
    public var isDark: Bool {
        didSet { refreshIdentity() }
    }
    public var colorFilter: LoomColorFilter? {
        didSet {
            if colorFilter?.isIdentity == true { colorFilter = nil }
            refreshIdentity()
        }
    }
    public private(set) var identity: Int
    private var holdsIdentity = false
    public var symbolsOnly = false
    public var images: ((String) -> CGImage?)?
    var contextImages: [String: CGImage]?
    public var icons: LoomIconSet?
    public var imageScale: CGFloat? = nil
    public var compactSegmentStyle: LoomCompactSegmentStyle?
    public var prefetchImages: (([String]) -> Void)?
    public var wallpaper: LoomWallpaperMode?
    public var wallpaperPhase = 0
    public var wallpaperProvider: (() -> (mode: LoomWallpaperMode?, phase: Int))?
    public var hostTextContentFilter: LoomHostTextContentFilter?

    public init(colors: [String: CGColor], fontSizes: [String: (CGFloat, String)]? = nil, isDark: Bool, images: ((String) -> CGImage?)? = nil) {
        self.colors = colors
        self.fontSizes = fontSizes ?? LoomTheme.baseFonts
        self.isDark = isDark
        self.images = images
        self.identity = LoomTheme.identity(colors, self.fontSizes, [:], isDark, nil, nil)
    }

    private mutating func refreshIdentity() {
        guard !holdsIdentity else { return }
        identity = LoomTheme.identity(colors, fontSizes, nativeFonts, isDark, colorFilter, fontFamily)
    }

    mutating func restyle(colors: [String: CGColor], fontSizes: [String: (CGFloat, String)], nativeFonts: [String: NSFont], identity: Int) {
        holdsIdentity = true
        self.colors = colors
        self.fontSizes = fontSizes
        self.nativeFonts = nativeFonts
        holdsIdentity = false
        self.identity = identity
    }

    static func identity(_ colors: [String: CGColor], _ fonts: [String: (CGFloat, String)], _ nativeFonts: [String: NSFont], _ dark: Bool, _ filter: LoomColorFilter?, _ family: LoomFontFamily?) -> Int {
        var colorHash = 0
        for (k, c) in colors {
            var h = Hasher()
            h.combine(k)
            h.combine(c.numberOfComponents)
            if let comps = c.components { for v in comps { h.combine(v) } }
            colorHash = colorHash &+ h.finalize()
        }
        var fontHash = 0
        for (k, f) in fonts {
            var h = Hasher()
            h.combine(k)
            h.combine(f.0)
            h.combine(f.1)
            fontHash = fontHash &+ h.finalize()
        }
        var h = Hasher()
        h.combine(colorHash)
        h.combine(fontHash)
        h.combine(nativeFonts)
        h.combine(dark)
        h.combine(filter)
        h.combine(family)
        return h.finalize()
    }

    public func samePalette(_ other: LoomTheme) -> Bool {
        identity == other.identity && colorFilter == other.colorFilter && symbolsOnly == other.symbolsOnly && isDark == other.isDark && imageScale == other.imageScale && icons === other.icons
            && compactSegmentStyle == other.compactSegmentStyle && colors == other.colors && sameFonts(other)
    }

    func resolvedImageScale(fallback: CGFloat) -> CGFloat {
        max(1, imageScale ?? fallback)
    }

    public func sameFonts(_ other: LoomTheme) -> Bool {
        nativeFonts == other.nativeFonts && fontFamily == other.fontFamily && fontSizes.count == other.fontSizes.count && fontSizes.allSatisfy { k, v in other.fontSizes[k].map { $0.0 == v.0 && $0.1 == v.1 } ?? false }
    }

    public static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor.loomSRGB(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    static let baseFonts: [String: (CGFloat, String)] = [
        "largeTitle": (26, "bold"), "title": (20, "semibold"), "title2": (17, "semibold"), "headline": (15, "semibold"),
        "body": (13, "regular"), "callout": (12, "regular"), "subheadline": (12, "regular"), "caption": (11, "regular"), "footnote": (10, "regular"),
    ]

    public static let light = LoomTheme(colors: [
        "text": rgb(0x000000), "secondary": rgb(0x8e8e93), "muted": rgb(0x6e6e73), "accent": rgb(0x2481cc), "accentText": rgb(0xffffff),
        "background": rgb(0xffffff), "groupedBackground": rgb(0xf4f4f5), "surface": rgb(0xf4f4f5), "card": rgb(0xffffff), "separator": rgb(0xe3e3e8),
        "red": rgb(0xff3b30), "green": rgb(0x34c759), "orange": rgb(0xff9500), "blue": rgb(0x007aff), "yellow": rgb(0xffcc00),
        "purple": rgb(0xaf52de), "pink": rgb(0xff2d55), "gray": rgb(0x8e8e93), "teal": rgb(0x30b0c7), "indigo": rgb(0x5856d6),
        "white": rgb(0xffffff), "black": rgb(0x000000), "clear": rgb(0, 0), "track": rgb(0xe5e5ea), "overlay": rgb(0x000000, 0.4),
    ].merging(systemColors(dark: false)) { $1 }, fontSizes: baseFonts, isDark: false)

    public static let dark = LoomTheme(colors: [
        "text": rgb(0xffffff), "secondary": rgb(0x8e8e93), "muted": rgb(0x98989d), "accent": rgb(0x3e88f7), "accentText": rgb(0xffffff),
        "background": rgb(0x1c1c1e), "groupedBackground": rgb(0x1c1c1e), "surface": rgb(0x2c2c2e), "card": rgb(0x242426), "separator": rgb(0x3a3a3c),
        "red": rgb(0xff453a), "green": rgb(0x30d158), "orange": rgb(0xff9f0a), "blue": rgb(0x0a84ff), "yellow": rgb(0xffd60a),
        "purple": rgb(0xbf5af2), "pink": rgb(0xff375f), "gray": rgb(0x8e8e93), "teal": rgb(0x40c8e0), "indigo": rgb(0x5e5ce6),
        "white": rgb(0xffffff), "black": rgb(0x000000), "clear": rgb(0, 0), "track": rgb(0x3a3a3c), "overlay": rgb(0x000000, 0.6),
    ].merging(systemColors(dark: true)) { $1 }, fontSizes: baseFonts, isDark: true)

    public static func systemColors(dark: Bool) -> [String: CGColor] {
        let named: [String: NSColor] = ["systemBlue": .systemBlue, "systemTeal": .systemTeal, "systemOrange": .systemOrange, "systemYellow": .systemYellow]
        var resolved: [String: CGColor] = [:]
        func resolve() {
            for (name, color) in named { resolved[name] = (color.usingColorSpace(.sRGB) ?? color).cgColor }
        }
        guard #available(macOS 10.14, *), let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) else {
            resolve()
            return resolved
        }
        if #available(macOS 11.0, *) {
            appearance.performAsCurrentDrawingAppearance(resolve)
        } else {
            let saved = NSAppearance.current
            NSAppearance.current = appearance
            resolve()
            NSAppearance.current = saved
        }
        return resolved
    }

    public func color(_ ref: ColorRef?, default d: String) -> CGColor {
        guard let ref = ref else { return colors[d] ?? LoomTheme.rgb(0) }
        return resolve(ref) ?? colors[d] ?? LoomTheme.rgb(0)
    }

    public func colorOrNil(_ ref: ColorRef?) -> CGColor? {
        guard let ref = ref else { return nil }
        return resolve(ref)
    }

    func resolve(_ ref: ColorRef) -> CGColor? {
        switch ref {
        case let .token(t): return colors[t] ?? shade(t)
        case let .rgba(v):
            let literal = LoomTheme.rgb(v >> 8, CGFloat(v & 0xff) / 255)
            return colorFilter?.apply(literal) ?? literal
        case let .themed(light, dark): return resolve(isDark ? dark : light)
        case let .alpha(base, o):
            guard let c = resolve(base) else { return nil }
            return c.copy(alpha: c.alpha * CGFloat(o)) ?? c
        case let .fixed(base, o):
            guard let c = resolve(base) else { return nil }
            return c.copy(alpha: CGFloat(o)) ?? c
        case let .shade(base, k):
            guard let c = resolve(base) else { return nil }
            return LoomTheme.shaded(c, CGFloat(k))
        case let .mix(a, b, t):
            guard let x = resolve(a).flatMap(LoomTheme.srgbComponents), let y = resolve(b).flatMap(LoomTheme.srgbComponents) else { return nil }
            let c = ColorRef.mixedComponents(x, y, t).map { CGFloat($0) }
            return CGColor.loomSRGB(red: c[0], green: c[1], blue: c[2], alpha: c[3])
        case let .mixColors(from, to, fraction):
            guard let a = resolve(from), let b = resolve(to) else { return nil }
            return LoomTheme.mixed(a, b, CGFloat(fraction))
        case let .mixHSB(from, to, fraction):
            guard let a = resolve(from).flatMap(LoomTheme.srgbComponents), let b = resolve(to).flatMap(LoomTheme.srgbComponents) else { return nil }
            return LoomTheme.mixedHSB(a, b, fraction)
        }
    }

    static func hsb(_ c: [Double]) -> [Double] {
        let high = Swift.max(c[0], c[1], c[2]), low = Swift.min(c[0], c[1], c[2]), delta = high - low
        guard delta > 0 else { return [0, 0, high] }
        var hue: Double
        if high == c[0] {
            hue = (c[1] - c[2]) / delta
        } else if high == c[1] {
            hue = (c[2] - c[0]) / delta + 2
        } else {
            hue = (c[0] - c[1]) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return [hue, delta / high, high]
    }

    static func rgb(hue: Double, saturation s: Double, brightness v: Double) -> [Double] {
        let h = (hue - hue.rounded(.down)) * 6
        let sector = Int(h) % 6, f = h - h.rounded(.down)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        switch sector {
        case 0: return [v, t, p]
        case 1: return [q, v, p]
        case 2: return [p, v, t]
        case 3: return [p, q, v]
        case 4: return [t, p, v]
        default: return [v, p, q]
        }
    }

    static func mixedHSB(_ from: [Double], _ to: [Double], _ fraction: Double) -> CGColor? {
        let a = hsb(from), b = hsb(to)
        var hue = b[0] - a[0]
        if hue > 0.5 { hue -= 1 }
        if hue < -0.5 { hue += 1 }
        let mixedHue = (a[0] + hue * fraction + 1).truncatingRemainder(dividingBy: 1)
        let c = rgb(hue: mixedHue, saturation: a[1] + (b[1] - a[1]) * fraction, brightness: a[2] + (b[2] - a[2]) * fraction)
        let alpha = from[3] + (to[3] - from[3]) * fraction
        guard let space = NSColorSpace.genericRGB.cgColorSpace else { return nil }
        return CGColor(colorSpace: space, components: [CGFloat(c[0]), CGFloat(c[1]), CGFloat(c[2]), CGFloat(alpha)])
    }

    static func srgbComponents(_ c: CGColor) -> [Double]? {
        guard let converted = c.converted(to: LoomRasterSpace.sRGB, intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count == 4 else { return nil }
        return parts.map { Double($0) }
    }

    static func shaded(_ c: CGColor, _ amount: CGFloat) -> CGColor? {
        let key = LoomTheme.ShadeKey(color: c, amount: amount)
        if let cached = LoomTheme.shades[key] { return cached }
        let made = LoomTheme.brightness(c, amount)
        if LoomTheme.shades.count > 64 { LoomTheme.shades.removeAll() }
        LoomTheme.shades[key] = made
        return made
    }

    struct MixKey: Hashable {
        let from: CGColor
        let to: CGColor
        let fraction: CGFloat
    }

    static var mixes: [MixKey: CGColor] = [:]

    static func mixed(_ from: CGColor, _ to: CGColor, _ fraction: CGFloat) -> CGColor? {
        let key = MixKey(from: from, to: to, fraction: fraction)
        if let known = mixes[key] { return known }
        guard let blendSpace = NSColorSpace.genericRGB.cgColorSpace, let outputSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let a = from.converted(to: blendSpace, intent: .defaultIntent, options: nil),
              let b = to.converted(to: blendSpace, intent: .defaultIntent, options: nil),
              let x = a.components, let y = b.components, x.count == 4, y.count == 4,
              let blended = CGColor(colorSpace: blendSpace, components: (0..<4).map { x[$0] + (y[$0] - x[$0]) * fraction }),
              let made = blended.converted(to: outputSpace, intent: .defaultIntent, options: nil) else { return nil }
        if mixes.count > 64 { mixes.removeAll() }
        mixes[key] = made
        return made
    }

    func shade(_ token: String) -> CGColor? {
        let amount: CGFloat
        let base: Substring
        if token.hasSuffix(".darker") {
            amount = 0.85
            base = token.dropLast(7)
        } else if token.hasSuffix(".lighter") {
            amount = 1.15
            base = token.dropLast(8)
        } else {
            return nil
        }
        guard let c = colors[String(base)] else { return nil }
        return LoomTheme.shaded(c, amount)
    }

    struct ShadeKey: Hashable {
        let color: CGColor
        let amount: CGFloat
    }

    static var shades: [ShadeKey: CGColor] = [:]

    static func brightness(_ c: CGColor, _ amount: CGFloat) -> CGColor? {
        guard let color = NSColor(cgColor: c)?.usingColorSpace(.deviceRGB) else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: saturation, brightness: brightness * amount, alpha: alpha).cgColor
    }

    static func weight(_ name: String) -> NSFont.Weight {
        switch name {
        case "ultraLight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return .regular
        }
    }

    public mutating func setNativeRichTruncationInk(_ ink: CGColor, for style: String) {
        colors[Self.nativeRichTruncationKey(style)] = ink
    }

    func nativeRichTruncationInk(_ style: String) -> ColorRef? {
        let key = Self.nativeRichTruncationKey(style)
        return colors[key].map { _ in .token(key) }
    }

    private static func nativeRichTruncationKey(_ style: String) -> String {
        "nativeRichTruncation." + style
    }

    func nativeFont(_ spec: FontSpec) -> NSFont? {
        guard let style = spec.style, spec.digits != true, spec.monospaced != true, spec.designName == nil, spec.featureSet == 0 else { return nil }
        let variant = spec.weight.flatMap { nativeFonts["\(style).\($0)"] }
        if let variant, spec.size.map({ $0 == variant.pointSize }) ?? true { return variant }
        guard let font = nativeFonts[style], spec.size.map({ $0 == font.pointSize }) ?? true else { return nil }
        return font
    }

    public func font(_ spec: FontSpec) -> NSFont {
        if let nativeFont = nativeFont(spec) { return nativeFont }
        let base = fontSizes[spec.style ?? "body"] ?? fontSizes["body"]!
        let size = max(1, min(200, spec.size ?? base.0))
        let weight = LoomTheme.weight(spec.weight ?? base.1)
        let font: NSFont
        if spec.digits == true {
            font = fontFamily?.digits(size, weight: weight) ?? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        } else if spec.monospaced == true {
            if #available(macOS 10.15, *) { font = NSFont.monospacedSystemFont(ofSize: size, weight: weight) } else { font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) }
        } else if spec.designName == "app" {
            font = LoomTextMetrics.hostFont(size: size, weight: weight) ?? NSFont.systemFont(ofSize: size, weight: weight)
        } else {
            font = fontFamily?.font(size, weight: weight) ?? NSFont.systemFont(ofSize: size, weight: weight)
        }
        let designed = spec.designName.flatMap { $0 == "app" ? nil : LoomTheme.font(font, design: $0, size: size) } ?? font
        guard let features = spec.features else { return designed }
        return LoomTheme.font(designed, features: features, size: size)
    }

    static func font(_ font: NSFont, features: String, size: CGFloat) -> NSFont {
        let settings: [[NSFontDescriptor.FeatureKey: Any]] = features.split(separator: ",").map {
            [NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureTag as String): String($0), NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureValue as String): 1]
        }
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: settings])
        return NSFont(descriptor: descriptor, size: size) ?? font
    }

    static func font(_ font: NSFont, design: String, size: CGFloat) -> NSFont {
        guard #available(macOS 10.15, *) else { return font }
        let system: NSFontDescriptor.SystemDesign
        switch design {
        case "rounded": system = .rounded
        case "serif": system = .serif
        default: system = .monospaced
        }
        guard let descriptor = font.fontDescriptor.withDesign(system), let designed = NSFont(descriptor: descriptor, size: size) else { return font }
        return designed
    }
}

public struct LoomUIContext {
    #if DEBUG
    public struct LiveAppearance {
        let theme: (LoomTheme) -> LoomTheme
        let observe: (@escaping () -> Void) -> LoomLiveRevisions.Subscription

        public init(theme: @escaping (LoomTheme) -> LoomTheme,
                    observe: @escaping (@escaping () -> Void) -> LoomLiveRevisions.Subscription) {
            self.theme = theme
            self.observe = observe
        }
    }

    public var liveAppearance: LiveAppearance?
    #endif
    public var theme: LoomTheme
    public var localize: (String) -> String
    public var locale: Locale?
    public var timeZone: TimeZone?
    public var nativeControls: Set<NodeKind>
    public var makeNativeControl: LoomNativeControlFactory?
    public var measureNativeControl: LoomNativeControlMeasure?
    public var previewNativeControl: LoomNativeControlPreview?
    public var makeGlass: LoomGlassFactory?
    public var makeGlassGroup: LoomGlassGroupFactory?
    public var usesFrameTimers = false
    public var maximumElements = LoomRuntimeLimits.elements
    public var virtualizesLists = true
    public var libraries: LoomLibraries = .standard
    public var format: ((String, [Value]) -> String?)?
    public var textMenu: LoomTextMenuPresenter?
    public var profiler: LoomProfiler?
    public var copyText: LoomTextCopier?
    public var copyAttributedText: LoomAttributedTextCopier?

    public func makeEnvironment() -> LoomEnvironment {
        ContextEnvironment(self)
    }

    public init(theme: LoomTheme, localize: @escaping (String) -> String, nativeControls: Set<NodeKind> = [], makeNativeControl: LoomNativeControlFactory? = nil, measureNativeControl: LoomNativeControlMeasure? = nil) {
        self.theme = theme
        self.localize = localize
        self.nativeControls = nativeControls
        self.makeNativeControl = makeNativeControl
        self.measureNativeControl = measureNativeControl
    }
}

final class ContextEnvironment: LoomEnvironment, LoomTextFontProvider, LoomSpanTextLayout, LoomSeedObserver {
    var onSeed: ((Int) -> Void)?
    func seed(_ value: Int) { onSeed?(value) }
    var theme: LoomTheme {
        didSet { detachedTextSystem?.theme = theme }
    }
    weak var textSystem: TextSystem?
    private var detachedTextSystem: TextSystem?
    let localize: (String) -> String
    let locale: Locale?
    let timeZone: TimeZone?
    var loomLocale: Locale { locale ?? LoomEnvironmentDefaults.locale }
    var loomTimeZone: TimeZone { timeZone ?? LoomEnvironmentDefaults.timeZone }
    let format: ((String, [Value]) -> String?)?
    init(_ context: LoomUIContext) {
        self.theme = context.theme
        self.localize = context.localize
        self.locale = context.locale
        self.timeZone = context.timeZone
        self.format = context.format
    }
    func localized(_ key: String) -> String { localize(key) }
    func formatted(_ key: String, _ args: [Value]) -> String? { format?(key, args) }
    func loomTextFont(style: String, weight: String?, size: CGFloat?) -> NSFont? {
        theme.font(FontSpec(style: style, size: size, weight: weight))
    }
    func loomSpanTextSize(_ spans: Value, style: Style, maxWidth: CGFloat, lineLimit: Int?) -> (size: CGSize, lines: Int)? {
        if let textSystem {
            detachedTextSystem = nil
            return textSystem.spanSize(spans, style: style, maxWidth: maxWidth, lineLimit: lineLimit)
        }
        let detached = detachedTextSystem ?? TextSystem(theme: theme, hostTextRegistry: nil)
        detachedTextSystem = detached
        return detached.spanSize(spans, style: style, maxWidth: maxWidth, lineLimit: lineLimit)
    }
}

public final class LoomThemeStyle {
    private struct Applied {
        let baseIdentity: Int
        let baseColors: [String: CGColor]
        let baseFontSizes: [String: (CGFloat, String)]
        let baseNativeFonts: [String: NSFont]
        let isDark: Bool
        let colorFilter: LoomColorFilter?
        let fontFamily: LoomFontFamily?
        let colors: [String: CGColor]
        let fontSizes: [String: (CGFloat, String)]
        let nativeFonts: [String: NSFont]
        let identity: Int

        func matches(_ theme: LoomTheme) -> Bool {
            baseIdentity == theme.identity && isDark == theme.isDark && colorFilter == theme.colorFilter && fontFamily == theme.fontFamily && baseColors == theme.colors &&
                baseNativeFonts == theme.nativeFonts && baseFontSizes.count == theme.fontSizes.count &&
                baseFontSizes.allSatisfy { key, value in theme.fontSizes[key].map { $0.0 == value.0 && $0.1 == value.1 } ?? false }
        }
    }

    public let colors: [String: CGColor]
    public let fontSizes: [String: CGFloat]
    private let lock = NSLock()
    private var applied: Applied?
    private var computeCount = 0

    public init(colors: [String: CGColor] = [:], fontSizes: [String: CGFloat] = [:]) {
        self.colors = colors
        self.fontSizes = fontSizes
    }

    public var isEmpty: Bool { colors.isEmpty && fontSizes.isEmpty }

    var computations: Int {
        lock.lock()
        defer { lock.unlock() }
        return computeCount
    }

    public func apply(to theme: inout LoomTheme) {
        guard !isEmpty else { return }
        lock.lock()
        let known = applied
        lock.unlock()
        if let known, known.matches(theme) {
            theme.restyle(colors: known.colors, fontSizes: known.fontSizes, nativeFonts: known.nativeFonts, identity: known.identity)
            return
        }
        var colors = theme.colors
        for (key, color) in self.colors { colors[key] = color }
        var fonts = theme.fontSizes
        var native = theme.nativeFonts
        for (key, size) in fontSizes {
            fonts[key] = (size, theme.fontSizes[key]?.1 ?? "regular")
            native[key] = nil
        }
        let identity = LoomTheme.identity(colors, fonts, native, theme.isDark, theme.colorFilter, theme.fontFamily)
        let made = Applied(baseIdentity: theme.identity, baseColors: theme.colors, baseFontSizes: theme.fontSizes, baseNativeFonts: theme.nativeFonts,
                           isDark: theme.isDark, colorFilter: theme.colorFilter, fontFamily: theme.fontFamily, colors: colors, fontSizes: fonts, nativeFonts: native, identity: identity)
        lock.lock()
        applied = made
        computeCount += 1
        lock.unlock()
        theme.restyle(colors: colors, fontSizes: fonts, nativeFonts: native, identity: identity)
    }
}

extension LoomTheme {
    public static func usesDocumentTokens(_ meta: LoomRecord) -> Bool {
        meta["tokens"] != nil || meta["tokensState"]?.asString != nil
    }

    public func applyingDocumentTokens(_ meta: LoomRecord, state: Value? = nil) -> LoomTheme {
        var overrides: [(String, Value)] = []
        if case let .record(tokens)? = meta["tokens"] { overrides += tokens.dictionary.map { ($0.key, $0.value) } }
        if case let .record(tokens)? = state { overrides += tokens.dictionary.map { ($0.key, $0.value) } }
        guard !overrides.isEmpty else { return self }
        var colors = self.colors
        for (name, value) in overrides {
            guard let text = value.asString, let ref = ColorRef(string: text), let color = colorOrNil(ref) else { continue }
            colors[name] = color
        }
        guard colors != self.colors else { return self }
        var theme = self
        theme.colors = colors
        return theme
    }
}
