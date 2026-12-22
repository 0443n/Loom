import AppKit
@testable import LoomUI
import Metal
import XCTest

private final class FakeGlassRenderer: ValueTransformer {
    static var isSupported = true
    override func transformedValue(_ value: Any?) -> Any? { (value as? [Any])?.count == 1 ? Self.isSupported : false }
}

final class GlassBackendTests: XCTestCase {
    private func backends(_ environment: [String: String] = [:], supported: Bool = true) -> LoomGlassBackends {
        LoomGlassBackends(environment: environment) { _ in
            FakeGlassRenderer.isSupported = supported
            return LoomGlassGPUI(FakeGlassRenderer())
        }
    }

    func testMetalIsTheDefault() {
        let backends = backends()
        XCTAssertEqual(backends.requested, .metal)
        XCTAssertEqual(backends.active, .metal)
        XCTAssertFalse(backends.isRequestedByEnvironment)
    }

    func testTheEnvironmentChoosesTheBackend() {
        XCTAssertEqual(backends(["TG_LOOM_GLASS_BACKEND": "gpui"]).active, .gpui)
        XCTAssertTrue(backends(["TG_LOOM_GLASS_BACKEND": "metal"]).isRequestedByEnvironment)
        XCTAssertFalse(backends(["TG_LOOM_GLASS_BACKEND": "vulkan"]).isRequestedByEnvironment)
    }

    func testTheBackendCanBeSwitchedBothWays() {
        let backends = backends()
        backends.requested = .gpui
        XCTAssertEqual(backends.active, .gpui)
        backends.requested = .metal
        XCTAssertEqual(backends.active, .metal)
        XCTAssertNil(backends.gpui)
    }

    func testMetalIsReportedWhenGPUIIsNotAvailable() {
        let backends = backends(["TG_LOOM_GLASS_BACKEND": "gpui"], supported: false)
        XCTAssertEqual(backends.requested, .gpui)
        XCTAssertEqual(backends.active, .metal)
    }

    func testTheRendererIsLookedUpOnceUntilTheSetupChanges() {
        var lookups = 0
        let backends = LoomGlassBackends(environment: ["TG_LOOM_GLASS_BACKEND": "gpui"]) { _ in
            lookups += 1
            return nil
        }
        _ = (backends.gpui, backends.gpui, backends.active)
        XCTAssertEqual(lookups, 1)
        backends.bundle = Bundle(for: Self.self)
        _ = backends.gpui
        XCTAssertEqual(lookups, 2)
    }
}
