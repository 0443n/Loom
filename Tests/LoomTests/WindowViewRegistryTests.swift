import LoomCore
import XCTest

final class WindowViewRegistryTests: XCTestCase {
    private final class FakeWindow {}
    private final class FakeView {
        weak var window: FakeWindow?
        init(_ window: FakeWindow?) { self.window = window }
    }

    func testAttachDetachAndReparentPruning() {
        let registry = LoomWindowViewRegistry<FakeWindow, FakeView>(windowOfView: { $0.window })
        let w1 = FakeWindow()
        let w2 = FakeWindow()
        let v1 = FakeView(w1)
        let v2 = FakeView(w1)

        registry.attach(v1, to: w1)
        registry.attach(v2, to: w1)
        XCTAssertEqual(registry.attachedViewCount(in: w1), 2)
        XCTAssertEqual(registry.trackedWindowCount, 1)

        v2.window = w2
        XCTAssertEqual(registry.attachedViewCount(in: w1), 1)
        let liveW1 = registry.views(of: w1)
        XCTAssertEqual(liveW1.count, 1)
        XCTAssertTrue(liveW1[0] === v1)

        registry.detach(v1, from: w1)
        XCTAssertEqual(registry.trackedWindowCount, 0)
        XCTAssertTrue(registry.views(of: w1).isEmpty)
    }

    func testDeallocatedViewsAndWindowsArePruned() {
        let registry = LoomWindowViewRegistry<FakeWindow, FakeView>(windowOfView: { $0.window })
        var w: FakeWindow? = FakeWindow()
        var v: FakeView? = FakeView(w)
        registry.attach(v!, to: w!)
        XCTAssertEqual(registry.allViews().count, 1)

        v = nil
        XCTAssertTrue(registry.views(of: w!).isEmpty)
        XCTAssertEqual(registry.trackedWindowCount, 0)

        var temporaryView: FakeView? = FakeView(w)
        registry.attach(temporaryView!, to: w!)
        temporaryView = nil
        w = nil
        XCTAssertTrue(registry.allViews().isEmpty)
        XCTAssertEqual(registry.trackedWindowCount, 0)
    }
}
