#if DEBUG || LOOM_TEST_CLOCK
import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

private final class FlippedPage: NSView {
    override var isFlipped: Bool { true }
}

private final class CubePage: LoomHostFramedControl {
    let view: NSView = {
        let view = FlippedPage()
        view.wantsLayer = true
        return view
    }()
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
    func slotChanged(_ frame: CGRect) { view.frame = frame }
}

@MainActor
final class NativeCubeFollowTests: XCTestCase {
    private static let box = CGRect(x: 270, y: 20, width: 360, height: 640)
    private static let source = """
    state progress = 0.0
    state direction = "left"
    state on = true
    ZStack(alignment: .topLeading) {
        for page in ["a", "b"] key page {
            Media("page:" + page).frame(width: 900, height: 700).backface(false).id(page)
        }
    }.frame(width: 900, height: 700).cube(on ? ["progress": progress, "direction": direction, "settle": true, "box": [270, 20, 360, 640]] : nil).id("cube")
    """

    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        super.tearDown()
    }

    private func host() throws -> (LoomView, LoomTestAnimationClock, [String: NSView]) {
        let document = try Document(data: LoomCompiler.compile(Self.source).encoded())
        var pages: [String: NSView] = [:]
        let view = LoomView(document: document, frame: NSRect(x: 0, y: 0, width: 900, height: 700), media: { element, _ in
            let page = CubePage()
            pages[element.style.image] = page.view
            return page
        }, trust: .app, rendersInitially: false)
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.adoptBacking(of: window)
        window.contentView = view
        windows.append(window)
        let clock = try XCTUnwrap(LoomTestAnimationClock(view: view, framesPerSecond: 120))
        view.updateNow()
        return (view, clock, pages)
    }

    private func storyListFaces(in root: CALayer, progress: CGFloat, left: Bool) -> [CALayer] {
        let container = CALayer()
        container.frame = Self.box
        root.addSublayer(container)
        var faces: [CALayer] = []
        for _ in 0..<2 {
            let face = CALayer()
            face.bounds = CGRect(origin: .zero, size: Self.box.size)
            face.anchorPoint = CGPoint(x: 1, y: 1)
            face.position = CGPoint(x: Self.box.width, y: Self.box.height)
            container.addSublayer(face)
            faces.append(face)
        }
        var turned = CATransform3DIdentity
        if left {
            turned = CATransform3DRotate(turned, .pi / 2, 0, 1, 0)
            turned = CATransform3DTranslate(turned, Self.box.width, 0, 0)
        } else {
            turned = CATransform3DTranslate(turned, -Self.box.width, 0, 0)
            turned = CATransform3DRotate(turned, -.pi / 2, 0, 1, 0)
        }
        faces[1].transform = turned
        var perspective = CATransform3DIdentity
        perspective.m34 = 1.0 / -3500
        container.sublayerTransform = perspective
        let sign: CGFloat = left ? -1 : 1
        let half = Self.box.width / 2
        container.setValue(NSNumber(value: Double(sign * half * progress)), forKeyPath: "sublayerTransform.translation.x")
        container.setValue(NSNumber(value: Double(sign * .pi / 2 * progress)), forKeyPath: "sublayerTransform.rotation.y")
        container.setValue(NSNumber(value: Double(-half * progress)), forKeyPath: "sublayerTransform.translation.z")
        return faces
    }

    private func corners(of face: CALayer, in root: CALayer) -> [CGPoint] {
        [CGPoint.zero, CGPoint(x: Self.box.width, y: 0), CGPoint(x: 0, y: Self.box.height), CGPoint(x: Self.box.width, y: Self.box.height)]
            .map { face.convert($0, to: root) }
    }

    private func corners(ofPage page: CALayer, in root: CALayer) -> [CGPoint] {
        [CGPoint(x: Self.box.minX, y: Self.box.minY), CGPoint(x: Self.box.maxX, y: Self.box.minY),
         CGPoint(x: Self.box.minX, y: Self.box.maxY), CGPoint(x: Self.box.maxX, y: Self.box.maxY)]
            .map { page.convert($0, to: root) }
    }

    private func distance(_ a: [CGPoint], _ b: [CGPoint]) -> CGFloat {
        zip(a, b).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max() ?? .infinity
    }

    private func easeInEaseOut(_ t: CGFloat) -> CGFloat {
        func bezier(_ s: CGFloat, _ p1: CGFloat, _ p2: CGFloat) -> CGFloat { 3 * (1 - s) * (1 - s) * s * p1 + 3 * (1 - s) * s * s * p2 + s * s * s }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<60 {
            let mid = (low + high) / 2
            if bezier(mid, 0.42, 0.58) < t { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, 0, 1)
    }

    func testPagesTurnLikeTheStoryListCubeAtEveryProgress() throws {
        let (view, _, pages) = try host()
        let root = try XCTUnwrap(view.layer)
        let a = try XCTUnwrap(pages["page:a"]?.layer), b = try XCTUnwrap(pages["page:b"]?.layer)
        XCTAssertEqual(pages["page:a"]?.frame, CGRect(x: 0, y: 0, width: 900, height: 700))
        for direction in ["left", "right"] {
            for progress in [0.0, 0.1, 0.35, 0.5, 0.8, 1.0] {
                view.runtime.set("direction", .string(direction))
                view.runtime.set("progress", .double(progress))
                view.updateNow()
                let faces = storyListFaces(in: root, progress: CGFloat(progress), left: direction == "left")
                defer { faces.first?.superlayer?.removeFromSuperlayer() }
                XCTAssertLessThan(distance(corners(ofPage: a, in: root), corners(of: faces[0], in: root)), 0.01, "outgoing \(direction) \(progress)")
                XCTAssertLessThan(distance(corners(ofPage: b, in: root), corners(of: faces[1], in: root)), 0.01, "incoming \(direction) \(progress)")
                XCTAssertEqual(a.opacity, Float(1 - progress), accuracy: 0.0001)
                XCTAssertEqual(b.opacity, Float(progress), accuracy: 0.0001)
                XCTAssertEqual(pages["page:b"]?.frame, CGRect(x: 0, y: 0, width: 900, height: 700), "the slot keeps its unturned frame")
            }
        }
        view.runtime.set("on", .bool(false))
        view.updateNow()
        XCTAssertTrue(CATransform3DIsIdentity(a.transform))
        XCTAssertTrue(CATransform3DIsIdentity(b.transform))
        XCTAssertEqual(a.opacity, 1)
        XCTAssertEqual(b.opacity, 1)
    }

    func testSettleTurnsThePagesOnTheCubeCurveFrameByFrame() throws {
        let (view, clock, pages) = try host()
        let a = try XCTUnwrap(pages["page:a"]?.layer), b = try XCTUnwrap(pages["page:b"]?.layer)
        view.runtime.set("progress", .double(0.3))
        view.updateNow()
        view.runtime.set("progress", .double(1))
        view.updateNow()
        XCTAssertNotNil(b.animation(forKey: LoomView.cubeFollowKey))
        XCTAssertNotNil(a.animation(forKey: LoomView.cubeFadeFollowKey))
        let root = try XCTUnwrap(view.layer)
        var worst: CGFloat = 0
        for frame in 1...30 {
            clock.advance()
            let shownRoot = try XCTUnwrap(root.presentation())
            let progress = 0.3 + 0.7 * easeInEaseOut(min(1, CGFloat(frame) / 30))
            let faces = storyListFaces(in: root, progress: progress, left: true)
            defer { faces.first?.superlayer?.removeFromSuperlayer() }
            for (page, face) in [(a, faces[0]), (b, faces[1])] {
                let shown = try XCTUnwrap(page.presentation())
                worst = max(worst, distance(corners(ofPage: shown, in: shownRoot), corners(of: face, in: root)))
            }
        }
        XCTAssertLessThan(worst, 0.5, "page corners against the story list cube through the 0.25 s settle")
    }
}
#endif
