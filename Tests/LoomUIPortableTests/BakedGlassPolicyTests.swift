import LoomCore
@testable import LoomUI
import XCTest

final class BakedGlassPolicyTests: XCTestCase {
    private func spec(_ backdrop: Value) -> LoomGlassSpecPolicy {
        LoomGlassSpecPolicy(backdrop, cornerRadius: 0, darkTheme: false, backgroundLightness: 1)
    }

    func testTheFillIsTheTintOrTheCardOverTheBaseInBytes() {
        func fill(_ backdrop: Value, _ tint: [Double]? = nil, card: [Double]? = [0.2, 0.4, 0.6, 1]) -> [CGFloat] {
            LoomBakedGlassKey.fill(spec(backdrop), tint: tint, card: card).map { $0 * 255 }
        }
        XCTAssertEqual(fill(.null, [1, 0, 0, 0.5]), [255, 128, 128, 247])
        XCTAssertEqual(fill(["appearance": "dark"], [0, 0, 0, 0]), [43, 43, 46, 240])
        XCTAssertEqual(fill(["appearance": "dark"], [1, 0, 0, 1]), [255, 0, 0, 240])
        XCTAssertEqual(fill(.null), [194, 209, 224, 247])
        XCTAssertEqual(fill(["tintAlpha": 1]), [51, 102, 153, 247])
        XCTAssertEqual(fill(["appearance": "dark"]), [0, 0, 0, 77])
        XCTAssertEqual(fill(["appearance": "dark", "tintAlpha": 0.5]), [0, 0, 0, 107])
        XCTAssertEqual(fill(.null, [0, 1, 0]), [255, 255, 255, 247])
        XCTAssertEqual(fill(["tintAlpha": 1], card: nil), [255, 255, 255, 247])
        XCTAssertEqual(LoomBakedGlassKey.mix(spec(.null), tint: [1, 0, 0, 0.5], card: nil), [1, 0.5, 0.5, 0.97])
        XCTAssertEqual(LoomBakedGlassKey.mix(spec(["appearance": "dark", "tintAlpha": 0]), tint: nil, card: nil), [0.17, 0.17, 0.18, 0.94])
    }

    func testFillKeysAndNineSlice() {
        let a = LoomBakedFillKey(tint: nil, tintAlpha: 0.1, dark: false, card: [CGFloat(1), 1])
        let b = LoomBakedFillKey(tint: nil, tintAlpha: 0.2, dark: false, card: a.card)
        XCTAssertEqual(Set([a, a, b]).count, 2)
        let key = LoomBakedGlassKey(spec(["radius": 20, "border": false]), fill: [], size: CGSize(width: 16, height: 80), scale: 1.5)
        XCTAssertTrue(key.shadow && !key.border && !key.dark)
        XCTAssertEqual(key.radius, 8)
        XCTAssertEqual(key.side, 33)
        XCTAssertEqual(key.pixelSize, 50)
        XCTAssertEqual(key.rect, CGRect(x: 8, y: 8, width: 17, height: 17))
        XCTAssertEqual(key.contentsCenter, CGRect(x: 16.0 / 33, y: 16.0 / 33, width: 1.0 / 33, height: 1.0 / 33))
    }
}
