#if LOOM_PORTABLE
@testable import LoomDesktop
import CLoomHost
import LoomCompiler
import LoomCore
@testable import LoomNavigation
@testable import LoomUI
import XCTest

final class RowMotionStageTests: XCTestCase {
    private static var change: (() -> Void)?
    private let size = CGSize(width: 60, height: 160)
    private var stage: DesktopStage!
    private var view: LoomView!
    private var start = 0.0
    private var hostStart = 0.0
    private var shown = 0.0

    override func setUp() {
        super.setUp()
        DesktopStage.install()
    }

    override func tearDown() {
        (Desktop.layers, Desktop.screen, Desktop.back, Desktop.stage, Desktop.draw) = ([], nil, nil, nil, nil)
        LoomView.makeSurface = nil
        Desktop.ahead += 2
        LoomHostMotion.now = { LoomHostClock.now }
        LoomHostMotion.onNeedsFrame = nil
        (view, stage) = (nil, nil)
        super.tearDown()
    }

    private func showList() throws {
        let window = LoomViewWindow(size: size)
        view = LoomView(document: try LoomCompiler.compile("""
        state rows = [1, 2, 3]
        VStack(alignment: .leading, spacing: 20) {
            for row in rows key row {
                HStack(spacing: 0) {
                    Rect().fill("#000000").frame(width: 20, height: 20)
                    Media("sticker").frame(width: 20, height: 20)
                    Media("view").frame(width: 20, height: 20)
                }.cornerRadius(4).clip().id("row-\\(row)")
            }
            Spacer()
        }.frame(width: 60, height: 160).background("#ffffff")
        """), context: LoomUIContext(theme: .light, localize: { $0 }), frame: window.root.bounds, trust: .app)
        view.hostedLayers = { element in
            guard element.style.image == "sticker" else { return nil }
            let layer = SimpleLayer()
            layer.backgroundColor = .black
            return LoomHostedArtwork(layer)
        }
        view.media = { _, _ in
            let hosted = LoomHostView(frame: .zero)
            hosted.backgroundColor = .black
            return LoomHostedControl(hosted)
        }
        window.root.addSubview(view)
        view.updateNow()
        stage = try DesktopStage(window, title: "Rows")
        stage.show()
        for _ in 0..<2 {
            _ = RunLoop.main.run(mode: .default, before: .distantPast)
            Desktop.ahead += 0.5
            frame(Float(size.width), Float(size.height), 1, LoomHostClock.now)
        }
        let screen = try XCTUnwrap(view.surface as? Screen)
        (start, hostStart) = (screen.clock.now + 1, max(LoomHostMotion.now(), LoomHostMotion.latest) + 1)
        for clock in [screen.clock, stage.screen.clock] { clock.uptime = { 0 } }
    }

    private func show(at time: Double) {
        shown = time
        let hostTime = hostStart + time
        LoomHostMotion.now = { hostTime }
        stage.arrange(in: size, scale: 1, time: start + time)
        stage.screen.frame(size, scale: 1, time: start + time)
    }

    private static func step() -> Bool {
        guard let change else { return false }
        Self.change = nil
        change()
        return true
    }

    private func check(_ tops: [Int], at time: Double, after change: (() -> Void)? = nil, line: UInt = #line) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        var next = change == nil ? time : shown
        Self.change = change == nil ? nil : {
            change?()
            next = time
        }
        Desktop.draw = { [unowned self] _ in self.show(at: next) }
        XCTAssertTrue(loom_host_capture(file.path, Float(size.width), Float(size.height), 1, { frame($0, $1, $2, $3) }, { _, _, _, _, _, _ in }, { _, _, _, _, _ in }, { _, _, _ in }, { _ in RowMotionStageTests.step() }), line: line)
        let picture = try XCTUnwrap(TestPNG.decode(try Data(contentsOf: file)), line: line)
        func column(_ x: Int) -> [Int] { (0 ..< Int(size.height)).map { picture.rgb(x, $0).r } }
        let painted = column(10)
        XCTAssertEqual(painted.indices.filter { painted[$0] < 250 }, Set(tops.flatMap { $0 ..< $0 + 20 }).sorted(), "painted at \(time)", line: line)
        for (part, x) in [("sticker", 30), ("view", 50)] {
            XCTAssertLessThanOrEqual(zip(column(x), painted).map { abs($0 - $1) }.max() ?? 255, 2, "\(part) at \(time): \(column(x))", line: line)
        }
    }

    func testWhatARowHostsIsDrawnInsideItsMovingRow() throws {
        try showList()
        let motion = LoomRowMotion(policy: LoomRowMotionPolicy(document: try LoomCompiler.compile("""
        meta duration = 0.4
        meta curve = "linear"
        state entryDirectives = map(range(128), n => (floor(n / 4) % 2 == 1 ? 1 : 0) + (floor(n / 32) % 2 == 1 ? 4 : 0))
        Spacer()
        """)))
        func rows() -> [AnyHashable: Element] {
            Dictionary(uniqueKeysWithValues: (0...3).compactMap { row in view.element(id: "row-\(row)").map { (AnyHashable(row), $0) } })
        }
        func change(_ next: [Int], _ plan: LoomRowMotionPlan) {
            motion.begin(view: view, removing: plan.fadeOut, rows: rows)
            view.runtime.set("rows", .list(next.map { .int($0) }))
            view.updateNow()
            motion.end(plan, view: view, rows: rows)
        }
        try check([0, 40, 80], at: 0)
        change([0, 1, 2, 3], LoomRowMotionPlan(slides: true, fadeIn: [0]))
        try check([0, 40, 80], at: 0)
        try check([0, 10, 50, 90], at: 0.1)
        try check([0, 20, 60, 100], at: 0.2)
        change([1, 2, 3], LoomRowMotionPlan(slides: true))
        try check([20, 60, 100], at: 0.2)
        try check([15, 55, 95], at: 0.3)
        try check([0, 40, 80], at: 0.7)
        try check([0, 40, 70], at: 0.8) { change([1, 3], LoomRowMotionPlan(slides: true, fadeOut: [2])) }
        try check([0, 40], at: 1.2)
        change([0, 1, 3], LoomRowMotionPlan(slides: true))
        try check([0, 10, 50], at: 1.3)
        try check([0, 25, 50], at: 1.5) { change([0, 1], LoomRowMotionPlan(slides: true, fadeOut: [3])) }
    }
}
#endif
