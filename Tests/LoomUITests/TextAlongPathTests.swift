import AppKit
import CoreText
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class TextAlongPathTests: XCTestCase {
    override func tearDown() {
        TextLayer.reducesMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        super.tearDown()
    }

    func render(_ source: String) throws -> (LoomView, NSWindow, TextLayer) {
        let doc = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: doc, theme: .light, frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        view.updateNow()
        var layer: TextLayer?
        view.runtime.root.forEachDescendant { if $0.kind == .text, $0.style.id == "ring" { layer = $0.renderObject as? TextLayer } }
        return (view, window, try XCTUnwrap(layer))
    }

    func testRoundedRectPathWalksThePerimeterClockwise() {
        let path = LoomRoundedRectPath(rect: CGRect(x: 0, y: 0, width: 284, height: 316), radius: 34)
        let straight: CGFloat = 2 * (284 - 68) + 2 * (316 - 68)
        let arcs: CGFloat = 2 * CGFloat.pi * 34
        XCTAssertEqual(path.length, straight + arcs, accuracy: 0.001)
        let start = path.point(at: 0)
        XCTAssertEqual(start.point.x, 34, accuracy: 0.001)
        XCTAssertEqual(start.point.y, 0, accuracy: 0.001)
        let quarter: CGFloat = CGFloat.pi * 17 / 2
        let corner = path.point(at: 216 + quarter)
        XCTAssertEqual(corner.angle, .pi / 4, accuracy: 0.001)
        let diagonal: CGFloat = 34 * sin(CGFloat.pi / 4)
        XCTAssertEqual(corner.point.x, 250 + diagonal, accuracy: 0.001)
        XCTAssertEqual(corner.point.y, 34 - diagonal, accuracy: 0.001)
        let right = path.point(at: 216 + quarter * 2 + 10)
        XCTAssertEqual(right.point.x, 284, accuracy: 0.001)
        XCTAssertEqual(right.point.y, 44, accuracy: 0.001)
        let wrapped = path.point(at: path.length + 5)
        XCTAssertEqual(wrapped.point.x, 39, accuracy: 0.001)
        let behind = path.point(at: -5)
        let back: CGFloat = 34 - 34 * sin(CGFloat(5) / 34)
        XCTAssertEqual(behind.point.x, back, accuracy: 0.01)
    }

    func testClustersSitOnThePathAtTheirShapedAdvances() throws {
        TextLayer.reducesMotion = { true }
        let (_, window, layer) = try render("""
        ZStack(alignment: .topLeading) {
            Text("office · WiW ffi").font(size: 15).id("ring").alongPath(rect: [10, 10, 284, 316], radius: 34, offset: 40)
        }
        """)
        let letters = try XCTUnwrap(layer.pathLetters)
        let box = try XCTUnwrap(layer.box)
        let path = LoomRoundedRectPath(rect: CGRect(x: 10, y: 10, width: 284, height: 316), radius: 34)
        let pens = TextPathLetters.pens(box)
        XCTAssertGreaterThan(letters.clusters.count, 8)
        let distances = letters.clusters.map(\.distance)
        XCTAssertEqual(distances, distances.sorted())
        let expected = pens.values.map { $0.x + $0.advance / 2 }.sorted()
        for d in distances { XCTAssertTrue(expected.contains { abs($0 - d) < 0.001 }) }
        for c in letters.clusters {
            let at = path.point(at: c.distance + 40)
            XCTAssertEqual(c.layer.position.x, at.point.x, accuracy: 0.001)
            XCTAssertEqual(c.layer.position.y, at.point.y, accuracy: 0.001)
            XCTAssertEqual(atan2(c.layer.transform.m12, c.layer.transform.m11), at.angle > .pi ? at.angle - 2 * .pi : at.angle, accuracy: 0.001)
            XCTAssertNil(c.layer.animation(forKey: TextPathLetters.animationKey))
        }
        XCTAssertEqual(layer.glyphs?.opacity, 0)
        _ = window
    }

    func testArabicKeepsShapedAdvances() throws {
        TextLayer.reducesMotion = { true }
        let (_, window, layer) = try render("""
        ZStack(alignment: .topLeading) {
            Text("مرحبا بالعالم").font(size: 15).id("ring").alongPath(rect: [0, 0, 284, 316], radius: 34)
        }
        """)
        let letters = try XCTUnwrap(layer.pathLetters)
        let gaps = zip(letters.clusters.map(\.distance).sorted().dropFirst(), letters.clusters.map(\.distance).sorted()).map { $0 - $1 }
        XCTAssertGreaterThan(letters.clusters.count, 8)
        XCTAssertGreaterThan((gaps.max() ?? 0) - (gaps.min() ?? 0), 1)
        _ = window
    }

    func testSpeedRunsOnTheRenderServerFromEachClustersDistance() throws {
        TextLayer.reducesMotion = { false }
        let (_, window, layer) = try render("""
        ZStack(alignment: .topLeading) {
            Text("UQAR EBVW").font(size: 13).id("ring").alongPath(rect: [0, 0, 284, 316], radius: 34, speed: 18)
        }
        """)
        let letters = try XCTUnwrap(layer.pathLetters)
        let path = LoomRoundedRectPath(rect: CGRect(x: 0, y: 0, width: 284, height: 316), radius: 34)
        for c in letters.clusters {
            let move = try XCTUnwrap(c.layer.animation(forKey: TextPathLetters.animationKey) as? CAKeyframeAnimation)
            XCTAssertEqual(move.duration, CFTimeInterval(path.length / 18), accuracy: 0.0001)
            XCTAssertEqual(move.timeOffset, CFTimeInterval(c.distance / 18), accuracy: 0.0001)
            XCTAssertEqual(move.repeatCount, .infinity)
            XCTAssertNotNil(c.layer.animation(forKey: TextPathLetters.animationKey + ".rotation"))
        }
        _ = window
    }

    func testTextWithoutAlongPathMakesNoPathLayers() throws {
        let (_, window, layer) = try render("ZStack { Text(\"plain\").id(\"ring\") }")
        XCTAssertNil(layer.pathLetters)
        _ = window
    }
}
