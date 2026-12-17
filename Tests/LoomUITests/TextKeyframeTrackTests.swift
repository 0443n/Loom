import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

@MainActor
final class TextKeyframeTrackTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        super.tearDown()
    }

    private func make(_ source: String) throws -> (LoomView, LoomTestAnimationClock, TextLayer) {
        let doc = try Document(data: LoomCompiler.compile("ZStack(alignment: .topLeading) { \(source) }").encoded())
        let view = LoomView(document: doc, theme: .light, frame: NSRect(x: 0, y: 0, width: 200, height: 80), rendersInitially: false)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.adoptBacking(of: window)
        window.contentView = view
        windows.append(window)
        let clock = try XCTUnwrap(LoomTestAnimationClock(view: view, framesPerSecond: 120))
        view.updateNow()
        var layer: TextLayer?
        view.runtime.root.forEachDescendant { if $0.style.id == "t" { layer = $0.renderObject as? TextLayer } }
        return (view, clock, try XCTUnwrap(layer))
    }

    private func shown(_ layer: TextLayer) -> CGImage? {
        guard let contents = layer.textTrack?.presentation()?.contents else { return nil }
        return (contents as! CGImage)
    }

    func testTextTrackSwapsContentsOnCoreAnimationWithoutRenderPasses() throws {
        let (view, clock, layer) = try make("Text(\"A\").font(size: 20).keyframes(text: [\"A\", \"B\", \"C\", \"D\"], duration: 0.4).id(\"t\")")
        let track = try XCTUnwrap(layer.textTrack)
        let animation = try XCTUnwrap(track.animation(forKey: TextLayer.textTrackKey) as? CAKeyframeAnimation)
        XCTAssertEqual(animation.calculationMode, .discrete)
        XCTAssertEqual(animation.keyTimes?.map(\.doubleValue), [0, 0.25, 0.5, 0.75, 1])
        let frames = try XCTUnwrap(animation.values as? [CGImage])
        XCTAssertEqual(frames.count, 4)
        XCTAssertEqual(Set(frames.map { ObjectIdentifier($0) }).count, 4)
        XCTAssertNotNil(layer.glyphs?.animation(forKey: TextLayer.textTrackKey))
        let passes = view.renderPasses
        var seen: [CGImage?] = []
        for frame in 1 ... 60 {
            clock.advance()
            if [6, 18, 30, 42].contains(frame) { seen.append(shown(layer)) }
        }
        XCTAssertEqual(view.renderPasses, passes)
        XCTAssertTrue(seen[0] === frames[0])
        XCTAssertTrue(seen[1] === frames[1])
        XCTAssertTrue(seen[2] === frames[2])
        XCTAssertTrue(seen[3] === frames[3])
        XCTAssertNil(shown(layer))
        XCTAssertEqual(layer.glyphs?.presentation()?.opacity ?? 0, 1)
    }

    func testTimesStepTheFramesAndTheSameGlyphsShareRasters() throws {
        let (_, _, a) = try make("VStack { Text(\"x\").font(size: 20).keyframes(text: [\"A\", \"B\", \"A\"], times: [0, 0.5, 0.9], duration: 1).id(\"t\"); Text(\"y\").font(size: 20).keyframes(text: [\"B\", \"A\"], duration: 1) }")
        let animation = try XCTUnwrap(a.textTrack?.animation(forKey: TextLayer.textTrackKey) as? CAKeyframeAnimation)
        XCTAssertEqual(animation.keyTimes?.map(\.doubleValue), [0, 0.5, 0.9, 1])
        let frames = try XCTUnwrap(animation.values as? [CGImage])
        XCTAssertTrue(frames[0] === frames[2])
        XCTAssertFalse(frames[0] === frames[1])
    }

    func testRemovingTheTrackShowsTheTextAgain() throws {
        let doc = try Document(data: LoomCompiler.compile("state on = true\non stop { on = false }\nZStack { Text(\"A\").keyframes(text: on ? [\"B\", \"C\"] : [], duration: 5).id(\"t\") }").encoded())
        let view = LoomView(document: doc, theme: .light, frame: NSRect(x: 0, y: 0, width: 200, height: 80))
        view.updateNow()
        var layer: TextLayer?
        view.runtime.root.forEachDescendant { if $0.style.id == "t" { layer = $0.renderObject as? TextLayer } }
        XCTAssertNotNil(layer?.textTrack)
        XCTAssertTrue(view.handle("stop"))
        view.updateNow()
        XCTAssertNil(layer?.textTrack)
        XCTAssertNil(layer?.glyphs?.animation(forKey: TextLayer.textTrackKey))
        XCTAssertTrue(layer?.hasGlyphs ?? false)
    }
}
