import AppKit
import XCTest
@testable import LoomCore
@testable import LoomUI

final class LoomFontTests: XCTestCase {
    private let weights: [(LoomFontWeight, NSFont.Weight)] = [
        (.ultraLight, .ultraLight), (.thin, .thin), (.light, .light), (.regular, .regular), (.medium, .medium),
        (.semibold, .semibold), (.bold, .bold), (.heavy, .heavy), (.black, .black),
    ]

    func testFactoriesReturnTheSystemFonts() {
        for size: CGFloat in [9, 13, 13.5, 28] {
            XCTAssertEqual(LoomFont.systemFont(ofSize: size) as NSFont, NSFont.systemFont(ofSize: size))
            XCTAssertEqual(LoomFont.boldSystemFont(ofSize: size) as NSFont, NSFont.boldSystemFont(ofSize: size))
            for (weight, native) in weights {
                XCTAssertEqual(LoomFont.systemFont(ofSize: size, weight: weight) as NSFont, NSFont.systemFont(ofSize: size, weight: native))
                XCTAssertEqual(LoomFont.monospacedDigitSystemFont(ofSize: size, weight: weight) as NSFont, NSFont.monospacedDigitSystemFont(ofSize: size, weight: native))
            }
        }
    }

    func testMetricsMatchTheNativeFont() throws {
        for native in [NSFont.systemFont(ofSize: 13), try XCTUnwrap(NSFont(name: "Georgia", size: 14)), try XCTUnwrap(NSFont(name: "Menlo-Regular", size: 11.5))] {
            let font = native as LoomFont
            XCTAssertEqual([font.pointSize, font.ascender, font.descender, font.leading, font.capHeight, font.xHeight],
                           [native.pointSize, native.ascender, native.descender, native.leading, native.capHeight, native.xHeight])
            XCTAssertEqual(font.fontName, native.fontName)
            XCTAssertEqual(font.resized(20).pointSize, 20)
            XCTAssertEqual(font.resized(20) as NSFont, NSFont(descriptor: native.fontDescriptor, size: 20))
        }
    }

    func testAttributeValuesAcceptOnlyFonts() {
        XCTAssertEqual(LoomFont.attribute(NSFont.systemFont(ofSize: 13)), LoomFont.systemFont(ofSize: 13))
        XCTAssertEqual(LoomFont.attribute(LoomFont.systemFont(ofSize: 13)), LoomFont.systemFont(ofSize: 13))
        XCTAssertNil(LoomFont.attribute(NSColor.red))
        XCTAssertNil(LoomFont.attribute(nil))
    }

    func testImagesCompareByIdentity() throws {
        let context = try XCTUnwrap(LoomRasterSpace.context(width: 4, height: 2))
        let bitmap = try XCTUnwrap(context.makeImage())
        let image = LoomImage(bitmap, size: CGSize(width: 2, height: 1))
        XCTAssertEqual(image, image)
        XCTAssertNotEqual(image, LoomImage(bitmap, size: CGSize(width: 2, height: 1)))
        XCTAssertEqual(image.size, CGSize(width: 2, height: 1))
        XCTAssertEqual(image.cgImage(scale: 2)?.width, 4)
        XCTAssertNil(LoomImage(data: Data([1, 2, 3])))
    }
}
