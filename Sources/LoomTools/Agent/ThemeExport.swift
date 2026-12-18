import AppKit
@_spi(LoomTools) import LoomUI

extension LoomTheme {
    public var exported: [String: Any] {
        var colors: [String: String] = [:]
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB) {
            for (name, color) in self.colors {
                guard let c = color.converted(to: srgb, intent: .defaultIntent, options: nil), let p = c.components, p.count >= 3 else { continue }
                let a = p.count > 3 ? p[3] : 1
                colors[name] = String(format: "#%02x%02x%02x%02x", Int(round(p[0] * 255)), Int(round(p[1] * 255)), Int(round(p[2] * 255)), Int(round(a * 255)))
            }
        }
        var fonts: [String: [Any]] = [:]
        for (name, font) in fontSizes { fonts[name] = [Double(font.0), font.1] }
        return ["colors": colors, "fonts": fonts, "isDark": isDark]
    }

    public init?(exported: [String: Any]) {
        guard let colors = exported["colors"] as? [String: String] else { return nil }
        var cg: [String: CGColor] = [:]
        for (name, hex) in colors {
            guard hex.hasPrefix("#"), hex.count == 7 || hex.count == 9, let value = UInt32(hex.dropFirst(), radix: 16) else { continue }
            let has8 = hex.count == 9
            let rgb = has8 ? value >> 8 : value
            cg[name] = LoomTheme.rgb(rgb, has8 ? CGFloat(value & 0xff) / 255 : 1)
        }
        var fonts: [String: (CGFloat, String)]? = nil
        if let raw = exported["fonts"] as? [String: [Any]] {
            var f: [String: (CGFloat, String)] = [:]
            for (name, pair) in raw {
                if pair.count == 2, let size = (pair[0] as? NSNumber)?.doubleValue, let weight = pair[1] as? String { f[name] = (CGFloat(size), weight) }
            }
            fonts = f
        }
        let isDark = exported["isDark"] as? Bool ?? false
        for (name, color) in LoomTheme.systemColors(dark: isDark) where cg[name] == nil { cg[name] = color }
        self.init(colors: cg, fontSizes: fonts, isDark: isDark)
    }

    public static func exportThemes(_ themes: [(name: String, theme: LoomTheme)], to directory: URL, imageNames: [String]) {
        var out: [String: Any] = [:]
        for t in themes { out[t.name] = t.theme.exported }
        out["order"] = themes.map { $0.name }
        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) else { return }
        let images = directory.appendingPathComponent("images")
        let themesFile = directory.appendingPathComponent("themes.json")
        if (try? Data(contentsOf: themesFile)) == data, let existing = try? FileManager.default.contentsOfDirectory(atPath: images.path), Set(existing).isSuperset(of: imageNames.map { $0 + ".png" }) {
            return
        }
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try? data.write(to: themesFile, options: .atomic)
        guard let lookup = themes.first?.theme.images else { return }
        for name in imageNames {
            guard let image = lookup(name), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: images.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }

    public static func importThemes(from directory: URL) -> [(name: String, theme: LoomTheme)] {
        guard let json = (try? LoomToolJSON.read(directory.appendingPathComponent("themes.json")))?.json as? [String: Any] else { return [] }
        let images = directory.appendingPathComponent("images")
        var cache: [String: CGImage?] = [:]
        let lookup: (String) -> CGImage? = { name in
            if let hit = cache[name] { return hit }
            let image = NSImage(contentsOf: images.appendingPathComponent(name + ".png")).flatMap { img -> CGImage? in
                var rect = CGRect(origin: .zero, size: img.size)
                return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }
            cache[name] = image
            return image
        }
        let systemSymbols = ProcessInfo.processInfo.environment["LOOM_SHOT_SYMBOLS"] == "1"
        let order = json["order"] as? [String] ?? json.keys.sorted()
        return order.compactMap { name in
            guard var theme = (json[name] as? [String: Any]).flatMap({ LoomTheme(exported: $0) }) else { return nil }
            let colors = theme.colors
            var symbols = [String: CGImage]()
            theme.images = { key in
                guard systemSymbols, key.hasPrefix("symbol:"), key.utf8.count <= 128 else { return lookup(key) }
                if let existing = symbols[key] { return existing }
                let parts = key.split(separator: ":")
                guard #available(macOS 11.0, *), parts.count == 4, let size = Double(parts[2]), (1...128).contains(size),
                      let image = NSImage(systemSymbolName: String(parts[1]), accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .regular)) else { return lookup(key) }
                let color = colors[parts[3] == "gray" ? "secondary" : String(parts[3])].flatMap(NSColor.init(cgColor:)) ?? .gray
                let tinted = NSImage(size: image.size, flipped: false) { rect in
                    image.draw(in: rect)
                    color.setFill()
                    rect.fill(using: .sourceIn)
                    return true
                }
                let result = rasterize(tinted, scale: 2)
                symbols[key] = result
                return result
            }
            return (name, theme)
        }
    }

    static func rasterize(_ image: NSImage, scale: CGFloat) -> CGImage? {
        let width = Int((image.size.width * scale).rounded(.up)), height = Int((image.size.height * scale).rounded(.up))
        guard (1...1024).contains(width), (1...1024).contains(height),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: CGRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    public static func exportedImageNames(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("images").path)) ?? [])
            .filter { $0.hasSuffix(".png") }.map { String($0.dropLast(4)) }.sorted()
    }
}
