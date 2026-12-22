import AppKit
import XCTest
@testable import LoomCore
@testable import LoomUI

final class ThemeStyleTests: XCTestCase {
    func manual(_ base: LoomTheme) -> LoomTheme {
        var theme = base
        theme.colors["accent"] = LoomTheme.rgb(0x168acd)
        theme.colors["card"] = LoomTheme.rgb(0xfefefe)
        theme.fontSizes["body"] = (15, theme.fontSizes["body"]?.1 ?? "regular")
        theme.nativeFonts["body"] = nil
        return theme
    }

    let style = LoomThemeStyle(colors: ["accent": LoomTheme.rgb(0x168acd), "card": LoomTheme.rgb(0xfefefe)], fontSizes: ["body": 15])

    func testAStyleEqualsSettingEachFieldAndComputesOncePerBaseTheme() {
        var base = LoomTheme.light
        base.nativeFonts = ["body": NSFont.systemFont(ofSize: 13), "caption": NSFont.systemFont(ofSize: 11)]
        let expected = manual(base)
        for _ in 0..<4 {
            var styled = base
            style.apply(to: &styled)
            XCTAssertEqual(styled.identity, expected.identity)
            XCTAssertTrue(styled.samePalette(expected))
            XCTAssertNotNil(styled.nativeFonts["caption"])
            XCTAssertNil(styled.nativeFonts["body"])
        }
        XCTAssertEqual(style.computations, 1, "the same base theme reuses the styled palette and its identity")
        var dark = LoomTheme.dark
        style.apply(to: &dark)
        XCTAssertEqual(style.computations, 2)
        XCTAssertTrue(dark.samePalette(manual(LoomTheme.dark)))
        var changed = base
        changed.colors["text"] = LoomTheme.rgb(0x111111)
        style.apply(to: &changed)
        XCTAssertEqual(style.computations, 3, "a changed palette is styled again")
        XCTAssertTrue(changed.samePalette(manual({ var theme = base; theme.colors["text"] = LoomTheme.rgb(0x111111); return theme }())))
    }

    func testAStyledThemeKeepsItsOtherFieldsAndStillTracksChanges() {
        var base = LoomTheme.light
        base.imageScale = 2
        base.symbolsOnly = true
        base.images = { _ in nil }
        style.apply(to: &base)
        XCTAssertEqual(base.imageScale, 2)
        XCTAssertTrue(base.symbolsOnly)
        XCTAssertNotNil(base.images)
        var expected = manual(LoomTheme.light)
        expected.colors["red"] = LoomTheme.rgb(0x00ff00)
        base.colors["red"] = LoomTheme.rgb(0x00ff00)
        XCTAssertEqual(base.identity, expected.identity, "later changes compute the identity again")
        XCTAssertTrue(LoomThemeStyle().isEmpty)
    }

    func testFamilyFacesRespectWeightItalicsAndFallback() {
        let family = LoomFontFamily(id: "courier", postScriptName: "Courier", styles: [(.ultraLight, ""), (.semibold, "Bold")])
        XCTAssertEqual(family.font(13, weight: .regular).fontName, "Courier")
        XCTAssertEqual(family.font(13, weight: .heavy).fontName, "Courier-Bold")
        XCTAssertEqual(family.digits(12, weight: .regular).familyName, "Courier")
        for design in [LoomFontFamily.rounded, .serif, .monospaced] {
            XCTAssertTrue((design.font(13, weight: .semibold, italic: true) as NSFont).fontDescriptor.symbolicTraits.contains(.italic))
        }
        XCTAssertEqual(LoomFontFamily.system.digits(15, weight: .medium), LoomFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium))
        let missing = LoomFontFamily(id: "missing", postScriptName: "LoomMissingFont", styles: [])
        XCTAssertEqual(missing.font(12, weight: .light), LoomFont.systemFont(ofSize: 12, weight: .light))
    }

    func testAFontFamilyResolvesStyledTextAndDigitsAndChangesTheIdentity() {
        let serif = LoomFontFamily(id: "courier", font: { size, weight, _ in
            NSFont(name: weight.rawValue >= NSFont.Weight.semibold.rawValue ? "Courier-Bold" : "Courier", size: size) ?? .systemFont(ofSize: size)
        })
        var theme = LoomTheme.light
        let systemIdentity = theme.identity
        XCTAssertEqual(theme.font(FontSpec(style: "body")).fontName, NSFont.systemFont(ofSize: 13).fontName)
        theme.fontFamily = serif
        XCTAssertNotEqual(theme.identity, systemIdentity)
        XCTAssertFalse(theme.sameFonts(LoomTheme.light))
        XCTAssertEqual(theme.font(FontSpec(style: "body")).fontName, "Courier")
        XCTAssertEqual(theme.font(FontSpec(style: "body")).pointSize, 13)
        XCTAssertEqual(theme.font(FontSpec(style: "headline")).fontName, "Courier-Bold")
        XCTAssertEqual(theme.font(FontSpec(style: "caption", digits: true)).familyName, "Courier")
        XCTAssertEqual(theme.font(FontSpec(style: "body", monospaced: true)).fontName, LoomTheme.light.font(FontSpec(style: "body", monospaced: true)).fontName)
        var same = LoomTheme.light
        same.fontFamily = LoomFontFamily(id: "courier", font: { size, _, _ in .systemFont(ofSize: size) })
        XCTAssertEqual(same.identity, theme.identity, "a family is identified by its id")
        style.apply(to: &theme)
        XCTAssertEqual(theme.fontFamily, serif, "a style keeps the family")
        XCTAssertEqual(theme.font(FontSpec(style: "body")).fontName, "Courier")
        XCTAssertEqual(theme.font(FontSpec(style: "body")).pointSize, 15)
    }

    func testHostFontsAlsoMeasureDocumentText() {
        defer { LoomTextMetrics.setHostFonts(nil) }
        let font: Value = .record(["size": .int(13)])
        let system = LoomTextMeasure.measure("Telegram Desktop", font: font, maxWidth: nil, lineLimit: nil)
        LoomTextMetrics.setHostFonts { size, _ in NSFont(name: "Courier", size: size) ?? .systemFont(ofSize: size) }
        XCTAssertEqual(LoomTextMeasure.font(font).fontName, "Courier")
        let courier = LoomTextMeasure.measure("Telegram Desktop", font: font, maxWidth: nil, lineLimit: nil)
        XCTAssertNotEqual(courier[0], system[0], "a new family drops the cached sizes")
        LoomTextMetrics.setHostFonts(nil)
        XCTAssertEqual(LoomTextMeasure.font(font).fontName, NSFont.systemFont(ofSize: 13).fontName)
        XCTAssertEqual(LoomTextMeasure.measure("Telegram Desktop", font: font, maxWidth: nil, lineLimit: nil), system)
    }
}
