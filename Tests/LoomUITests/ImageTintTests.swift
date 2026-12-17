import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@_spi(LoomTools) @testable import LoomUI

final class ImageTintTests: XCTestCase {
    private static let name = "icon.tintProbe"

    private func twoColourIcon() -> CGImage {
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 16))
        context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 8, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    private func theme(_ base: LoomTheme = .light, accent: CGColor? = nil) -> LoomTheme {
        var theme = base
        let icon = twoColourIcon()
        theme.images = { $0 == ImageTintTests.name ? icon : nil }
        theme.imageScale = 1
        if let accent { theme.colors["accent"] = accent }
        return theme
    }

    private func view(_ body: String, theme: LoomTheme) throws -> LoomView {
        let doc = try Document(data: LoomCompiler.compile("VStack(spacing: 0) {\n\(body)\n}", trust: .app).encoded())
        let view = LoomView(document: doc, context: LoomUIContext(theme: theme, localize: { $0 }), frame: NSRect(x: 0, y: 0, width: 100, height: 60))
        view.wantsLayer = true
        view.setDeveloperRasterScale(1)
        view.updateNow()
        return view
    }

    private func shown(_ view: LoomView, _ id: String) throws -> CGImage {
        let element = try XCTUnwrap(view.element(id: id))
        let layer = try XCTUnwrap(element.renderObject as? ImageLayer)
        return try XCTUnwrap(layer.contents.map { $0 as! CGImage })
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        guard let data = context.makeImage()?.dataProvider?.data as Data? else { return [] }
        return Array(data.prefix(4))
    }

    private func assertColour(_ image: CGImage, x: Int, y: Int, _ expected: [UInt8], file: StaticString = #filePath, line: UInt = #line) {
        let got = pixel(image, x: x, y: y)
        for (a, b) in zip(got, expected) where abs(Int(a) - Int(b)) > 3 {
            XCTFail("pixel (\(x), \(y)) is \(got), expected \(expected)", file: file, line: line)
            return
        }
    }

    func testUntintedThemeBitmapKeepsItsColours() throws {
        let view = try view("Image(\"\(Self.name)\").id(\"icon\")", theme: theme())
        let image = try shown(view, "icon")
        assertColour(image, x: 2, y: 2, [0, 0, 255, 255])
        assertColour(image, x: 12, y: 12, [0, 255, 0, 255])
        assertColour(image, x: 12, y: 2, [0, 0, 0, 0])
    }

    func testTintFillsTheBitmapAlphaWithTheTokenColour() throws {
        let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let view = try view("Image(\"\(Self.name)\").tint(.accent).id(\"icon\")", theme: theme(accent: red))
        let image = try shown(view, "icon")
        assertColour(image, x: 2, y: 2, [255, 0, 0, 255])
        assertColour(image, x: 12, y: 12, [255, 0, 0, 255])
        assertColour(image, x: 12, y: 2, [0, 0, 0, 0])
    }

    func testTintFollowsAThemeChange() throws {
        let view = try view("Image(\"\(Self.name)\").tint(.accent).id(\"icon\")", theme: theme(accent: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)))
        view.theme = theme(.dark, accent: CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        view.updateNow()
        assertColour(try shown(view, "icon"), x: 12, y: 12, [0, 0, 255, 255])
    }

    func testHoverTintWinsOverTheImagesOwnTint() throws {
        let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let body = """
        Button { Image("\(Self.name)").tint(.accent).hoverTint(.white).id("icon") }.id("button").onTap { }
        """
        let view = try view(body, theme: theme(accent: red))
        assertColour(try shown(view, "icon"), x: 2, y: 2, [255, 0, 0, 255])
        let button = try XCTUnwrap(view.element(id: "button"))
        view.renderer.hoverTarget = button
        view.renderer.applyStateContent(button)
        assertColour(try shown(view, "icon"), x: 2, y: 2, [255, 255, 255, 255])
        view.renderer.hoverTarget = nil
        view.renderer.applyStateContent(button)
        assertColour(try shown(view, "icon"), x: 2, y: 2, [255, 0, 0, 255])
    }

    func testFlattenedImageTakesTheTintAndTheRenderKeySeparatesColours() throws {
        let doc = try Document(data: LoomCompiler.compile("VStack(spacing: 0) {\nImage(\"\(Self.name)\").tint(.accent).id(\"icon\")\n}", trust: .app).encoded())
        let red = theme(accent: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        let view = LoomView(document: doc, context: LoomUIContext(theme: red, localize: { $0 }), frame: NSRect(x: 0, y: 0, width: 100, height: 60))
        view.updateNow()
        let element = try XCTUnwrap(view.element(id: "icon"))
        let size = CGSize(width: 16, height: 16)
        let first = try XCTUnwrap(ImageLayer.image(for: element, size: size, theme: red, scale: 1))
        assertColour(first, x: 12, y: 12, [255, 0, 0, 255])
        let green = theme(accent: CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        let second = try XCTUnwrap(ImageLayer.image(for: element, size: size, theme: green, scale: 1))
        assertColour(second, x: 2, y: 2, [0, 255, 0, 255])
        XCTAssertFalse(first === second)
        XCTAssertTrue(ImageLayer.image(for: element, size: size, theme: red, scale: 1) === first)
    }

    private final class TwoColourSource: LoomImageSource {
        let icon: CGImage
        var loads = 0
        init(_ icon: CGImage) { self.icon = icon }
        func handles(_ name: String) -> Bool { name.hasPrefix("source:") }
        func loadImage(_ name: String, size: CGSize, scale: CGFloat, update: @escaping (CGImage?, Bool) -> Void) -> LoomImageRequest? {
            loads += 1
            update(icon, false)
            return nil
        }
    }

    func testTintRecoloursSourceBackedImagesAndFollowsTintChanges() throws {
        let source = TwoColourSource(twoColourIcon())
        let body = """
        state accentOn = true
        VStack(spacing: 0) {
            Image("source:icon").frame(width: 16, height: 16).tint(accentOn ? .accent : .white).id("tinted")
            Image("source:icon").frame(width: 16, height: 16).id("plain")
        }
        """
        let doc = try Document(data: LoomCompiler.compile(body, trust: .app).encoded())
        let view = LoomView(document: doc, context: LoomUIContext(theme: theme(accent: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)), localize: { $0 }),
                            frame: NSRect(x: 0, y: 0, width: 100, height: 60), images: source)
        view.wantsLayer = true
        view.setDeveloperRasterScale(1)
        view.updateNow()
        assertColour(try shown(view, "tinted"), x: 2, y: 2, [255, 0, 0, 255])
        assertColour(try shown(view, "tinted"), x: 12, y: 12, [255, 0, 0, 255])
        assertColour(try shown(view, "tinted"), x: 12, y: 2, [0, 0, 0, 0])
        assertColour(try shown(view, "plain"), x: 2, y: 2, [0, 0, 255, 255])
        let loads = source.loads
        view.runtime.set("accentOn", .bool(false))
        view.updateNow()
        XCTAssertGreaterThan(source.loads, loads)
        assertColour(try shown(view, "tinted"), x: 2, y: 2, [255, 255, 255, 255])
        assertColour(try shown(view, "plain"), x: 2, y: 2, [0, 0, 255, 255])
    }
}
