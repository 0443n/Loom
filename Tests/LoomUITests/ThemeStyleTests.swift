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
}
