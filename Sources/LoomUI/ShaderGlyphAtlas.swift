import AppKit
import CoreText
import LoomCore

struct LoomGlyphAtlasSpec: Equatable {
    static let maxGlyphs = 256
    static let fields: Set<String> = ["glyphs", "size", "weight", "design", "font", "digits", "wrap", "filter"]

    let glyphs: [String]
    let font: FontSpec

    init?(_ fields: LoomRecord) {
        guard case let .string(text)? = fields["glyphs"], !text.isEmpty, text.utf8.count <= 4096 else { return nil }
        for key in fields.keys where !LoomGlyphAtlasSpec.fields.contains(key) { return nil }
        var seen = Set<String>()
        var list: [String] = []
        for character in text {
            let glyph = String(character)
            if seen.insert(glyph).inserted { list.append(glyph) }
        }
        guard list.count <= LoomGlyphAtlasSpec.maxGlyphs else { return nil }
        glyphs = list
        var spec = FontSpec()
        if let size = fields["size"] {
            guard let d = size.asDouble, d.isFinite, d >= 1, d <= 200 else { return nil }
            spec.size = CGFloat(d)
        }
        if let weight = fields["weight"] {
            guard case let .string(w) = weight else { return nil }
            spec.weight = w
        }
        if let style = fields["font"] {
            guard case let .string(s) = style else { return nil }
            spec.style = s
        }
        if let design = fields["design"] { spec.design = FontSpec.designCode(design) }
        if let digits = fields["digits"] { spec.digits = digits.isTruthy }
        font = spec
    }
}

struct LoomGlyphAtlasLayout {
    let glyphs: [String]
    let lines: [CTLine]
    let columns: Int
    let rows: Int
    let cellPixels: (width: Int, height: Int)
    let originPixels: (x: Int, y: Int)
    let scale: CGFloat

    var pixelWidth: Int { columns * cellPixels.width }
    var pixelHeight: Int { rows * cellPixels.height }

    init?(glyphs: [String], font: NSFont, scale rawScale: CGFloat) {
        guard !glyphs.isEmpty, rawScale.isFinite else { return nil }
        let scale = max(1, min(4, rawScale))
        var minX: CGFloat = 0, maxX: CGFloat = 0, minY: CGFloat = 0, maxY: CGFloat = 0
        var lines: [CTLine] = []
        lines.reserveCapacity(glyphs.count)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: CGColor(gray: 1, alpha: 1)]
        for glyph in glyphs {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: attributes))
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let advance = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
            let ink = CTLineGetImageBounds(line, nil)
            minX = min(minX, ink.isNull ? 0 : ink.minX)
            maxX = max(maxX, advance, ink.isNull ? 0 : ink.maxX)
            minY = min(minY, -descent, ink.isNull ? 0 : ink.minY)
            maxY = max(maxY, ascent, ink.isNull ? 0 : ink.maxY)
            lines.append(line)
        }
        let pad: CGFloat = 1
        let left = Int(((-minX + pad) * scale).rounded(.up))
        let top = Int(((maxY + pad) * scale).rounded(.up))
        let right = Int(((maxX + pad) * scale).rounded(.up))
        let bottom = Int(((-minY + pad) * scale).rounded(.up))
        let cellWidth = left + right, cellHeight = top + bottom
        guard cellWidth > 0, cellHeight > 0 else { return nil }
        let columns = max(1, min(glyphs.count, max(1, 2048 / cellWidth), 16))
        let rows = (glyphs.count + columns - 1) / columns
        guard LoomShaderTextureSpec.valid(columns * cellWidth, rows * cellHeight) else { return nil }
        self.glyphs = glyphs
        self.lines = lines
        self.columns = columns
        self.rows = rows
        cellPixels = (cellWidth, cellHeight)
        originPixels = (left, top)
        self.scale = scale
    }

    func cells() -> (byGlyph: [String: LoomAtlasCell], ordered: [LoomAtlasCell]) {
        let w = Float(pixelWidth), h = Float(pixelHeight)
        let size = (Float(cellPixels.width) / Float(scale), Float(cellPixels.height) / Float(scale))
        let offset = (size.0 / 2 - Float(originPixels.x) / Float(scale), size.1 / 2 - Float(originPixels.y) / Float(scale))
        var byGlyph: [String: LoomAtlasCell] = [:]
        var ordered: [LoomAtlasCell] = []
        for (i, glyph) in glyphs.enumerated() {
            let c = i % columns, r = i / columns
            let cell = LoomAtlasCell(uv: [Float(c * cellPixels.width) / w, Float(r * cellPixels.height) / h, Float(cellPixels.width) / w, Float(cellPixels.height) / h], size: size, offset: offset)
            byGlyph[glyph] = cell
            ordered.append(cell)
        }
        return (byGlyph, ordered)
    }

    func render() -> CGImage? {
        guard let ctx = LoomRasterSpace.context(width: pixelWidth, height: pixelHeight) else { return nil }
        ctx.setShouldSmoothFonts(false)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.textMatrix = .identity
        ctx.scaleBy(x: scale, y: scale)
        for (i, line) in lines.enumerated() {
            let c = i % columns, r = i / columns
            let x = CGFloat(c * cellPixels.width + originPixels.x) / scale
            let y = CGFloat(pixelHeight - r * cellPixels.height - originPixels.y) / scale
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line, ctx)
        }
        return ctx.makeImage()
    }
}
