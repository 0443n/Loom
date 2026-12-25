import LoomCore
import XCTest

final class GlassLookTests: XCTestCase {
    private func spec(_ backdrop: Value, cornerRadius: CGFloat = 0, darkTheme: Bool = false) -> LoomGlassSpecPolicy {
        LoomGlassSpecPolicy(backdrop, cornerRadius: cornerRadius, darkTheme: darkTheme, backgroundLightness: 1)
    }

    private func look(_ backdrop: Value, cornerRadius: CGFloat = 0, tint: [Double]? = nil) -> MetalGlassLook {
        MetalGlassLook(spec(backdrop, cornerRadius: cornerRadius), keyWindow: true, interacting: false, tint: tint)
    }

    func testABackdropWithoutOptionsIsPlainGlass() {
        XCTAssertEqual(look(["material": "glass"]), MetalGlassLook())
        XCTAssertEqual(look("glass"), MetalGlassLook())
        let pressed = MetalGlassLook(spec(.null, darkTheme: true), keyWindow: false, interacting: true, tint: [1, 0, 0, 1])
        XCTAssertTrue(pressed.dark && pressed.interacting)
        XCTAssertFalse(pressed.keyWindow)
        XCTAssertEqual(pressed.tint, [1, 0, 0, 1])
    }

    func testOptionsOfTheBackdrop() {
        let full = look(["style": "clear", "clip": true, "contentLensing": 1, "radius": 7], cornerRadius: 30)
        XCTAssertTrue(full.clear && full.clip && full.contentLensing)
        XCTAssertEqual(full.radius, 7)
        XCTAssertEqual(look(["style": "regular", "clip": false, "contentLensing": .null], cornerRadius: 16), MetalGlassLook())
        let clipped = look(["clip": true]), lensed = look(["contentLensing": true])
        XCTAssertTrue(clipped.clip && !clipped.contentLensing && !lensed.clip && lensed.contentLensing)
    }

    func testBakedAndBlurredGlassIsNoLens() {
        let baked: Value = ["material": "glass", "look": "baked", "forceBlur": true], blurred: Value = ["material": "glass", "forceBlur": true]
        XCTAssertTrue(MetalGlassLook.isGlass(["material": "glass", "look": "live", "forceBlur": false]))
        XCTAssertTrue([baked, blurred, ["look": "live"], "glass", .null].allSatisfy { !MetalGlassLook.isGlass($0) })
        XCTAssertTrue(MetalGlassLook.isBaked(baked))
        XCTAssertTrue([blurred, ["look": "baked"], ["material": "window", "look": "baked"], "baked"].allSatisfy { !MetalGlassLook.isBaked($0) })
    }
}
