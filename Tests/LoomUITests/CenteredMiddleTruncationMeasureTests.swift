import AppKit
import XCTest
@testable import LoomCore
@testable import LoomUI

final class CenteredMiddleTruncationMeasureTests: XCTestCase {
    static let titles = [
        "All", "New Chat", "General", "Anna", "Anna-Maria Kowalski-Brandt von Hohenberg", "Supercalifragilisticexpialidocious",
        "محمد عبد الله الحسيني", "שלום עולם ומה שלומכם", "王小明 测试 通话 群组 讨论", "👨‍👩‍👧‍👦 Family chat 🇺🇸🇩🇪",
        "🔥🔥🔥🔥🔥🔥🔥🔥🔥🔥🔥🔥", "Mixed English и русский текст", "a b c d e f g h i j k l m n o p q r s t", "", " ", "Ünïcödé Tëst Çhät",
        "office ffi fl ligatures here", "Line one\nLine two\nLine three",
    ]

    func testMiddleTruncatedCenteredTitlesMatchShapeAttributedText() throws {
        for size in [CGFloat(13), 15, 11] {
            let font = NSFont.systemFont(ofSize: size)
            for width in [CGFloat(70), 54, 120] {
                for limit in [1, 2] {
                    for title in Self.titles {
                        let measured = LoomTextMeasure.measure(.string(title), font: .record(["size": .double(Double(size)), "truncation": .string("middle")]), maxWidth: .double(Double(width)), lineLimit: .int(limit))
                        let attributed = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.textColor])
                        let legacy = TextSystem.shapeAttributedText(attributed, maxWidth: width, alignment: .center, lineLimit: limit, truncation: .middle)
                        let label = "\(title) \(size) \(width) \(limit)"
                        XCTAssertEqual(measured[0], Double(legacy?.size.width ?? 0), accuracy: 0.01, label)
                        XCTAssertEqual(measured[1], Double(legacy?.size.height ?? 0), accuracy: 0.01, label)
                    }
                }
            }
        }
    }
}
