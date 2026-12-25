@testable import Loom3D
import LoomCompiler
@testable import LoomCore
import LoomSIMD
import LoomUI
import XCTest

final class SceneRuntime3DTests: XCTestCase {
    func testConfigEffectiveFlagsAndClamping() {
        let record: Value = .record([
            "background": .string("#112233"),
            "fog": .list([.double(5), .double(25)]),
            "seed": .double(-42),
            "idleFps": .double(120),
            "frost": .double(2),
            "gust": .double(9),
            "wetness": .double(-1),
            "vignette": .double(0.75),
            "contactShadows": .bool(true),
            "linear": .bool(true),
            "ascii": .bool(true),
        ])
        let linearConfig = SceneConfig3D(record, ambientFps: 60)
        XCTAssertEqual(linearConfig.seed, 42)
        XCTAssertEqual(linearConfig.idleFps, 60)
        XCTAssertEqual(linearConfig.frost, 1)
        XCTAssertEqual(linearConfig.gust, 6)
        XCTAssertEqual(linearConfig.wetness, 0)
        XCTAssertEqual(linearConfig.resolvedFogColor, linearConfig.background)
        XCTAssertEqual(linearConfig.fog?.near, 5)
        XCTAssertEqual(linearConfig.fog?.far, 25)
        XCTAssertNil(linearConfig.effectiveAscii)
        XCTAssertFalse(linearConfig.effectiveContactShadows)
        XCTAssertEqual(linearConfig.effectiveVignette, 0)
        XCTAssertEqual(linearConfig.effectiveAtmosphere.mist, 0)

        let asciiConfig = SceneConfig3D(.record([
            "vignette": .double(0.6),
            "ascii": .bool(true),
            "linear": .bool(false),
        ]))
        XCTAssertNotNil(asciiConfig.effectiveAscii)
        XCTAssertTrue(asciiConfig.effectiveContactShadows)
        XCTAssertEqual(asciiConfig.effectiveVignette, 0)

        let plainConfig = SceneConfig3D(.record(["vignette": .double(0.6)]))
        XCTAssertEqual(plainConfig.effectiveVignette, 0.6, accuracy: 0.0001)
    }

    func testSpatialPausedReflectsLiveContainerScene3DRecord() throws {
        let runtime = LoomRuntime(document: try LoomCompiler.compile("""
        state paused = false
        Scene3D(paused: paused) { Mesh(.box).id("box") }
        """), trust: .app)
        _ = runtime.flush()
        let container = try XCTUnwrap(runtime.root)
        container.frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        let driver = SceneDriver3D(trust: .app)
        driver.sync(container)
        XCTAssertFalse(driver.spatialPaused)
        runtime.set("paused", .bool(true))
        _ = runtime.flush()
        XCTAssertTrue(driver.spatialPaused)
    }

    func testDispatchPhysicsEventsHandlesSettleReentrancySafely() throws {
        let runtime = LoomRuntime(document: try LoomCompiler.compile("""
        Scene3D(shadows: false) {
            Mesh(.plane).size([10, 1, 10]).body3d(.static).id("floor")
            Mesh(.sphere).position([0, 1.5, 0]).body3d(.dynamic).id("ball")
        }
        """), trust: .app)
        _ = runtime.flush()
        let container = try XCTUnwrap(runtime.root)
        container.frame = CGRect(x: 0, y: 0, width: 64, height: 64)

        let core = SceneRuntime3D()
        core.handlers = ["settle3d"]
        _ = core.scene.sync(container)
        core.syncPhysics(trust: .app, fixedTicking: false) { _ in }
        let physics = try XCTUnwrap(core.physics)
        for _ in 0..<240 { _ = physics.advance(1.0 / 60) }
        XCTAssertTrue(physics.sleeping)

        core.physicsAwake = true
        var settled = 0
        core.dispatchPhysicsEvents { name, _ in
            if name == "settle3d" {
                settled += 1
                core.physics = nil
            }
        }
        XCTAssertEqual(settled, 1)
        XCTAssertFalse(core.physicsAwake)
    }

    private func dropped(_ handlers: Set<String> = []) throws -> (core: SceneRuntime3D, physics: ScenePhysics, runtime: LoomRuntime) {
        let runtime = LoomRuntime(document: try LoomCompiler.compile("""
        Scene3D(shadows: false) {
            Mesh(.plane).size([10, 1, 10]).body3d(.static).id("floor")
            Mesh(.sphere).position([0, 1.5, 0]).body3d(.dynamic).id("ball")
        }
        """), trust: .app)
        _ = runtime.flush()
        let core = SceneRuntime3D()
        core.handlers = handlers
        _ = core.scene.sync(try XCTUnwrap(runtime.root))
        core.syncPhysics(trust: .app, fixedTicking: false) { _ in }
        return (core, try XCTUnwrap(core.physics), runtime)
    }

    func testASceneSettlesWhenItsCameraMovesInTheSameFrame() throws {
        let (core, physics, _) = try dropped(["settle3d"])
        physics.world.watchdog.enabled = false
        var settled = 0
        for frame in 0..<600 where settled == 0 {
            core.advanceScene(1.0 / 60, stepPhysics: true)
            core.applyConfig(.record(["gust": .double(Double(frame % 2))]), trust: .app) { _ in }
            core.dispatchPhysicsEvents { name, _ in if name == "settle3d" { settled += 1 } }
        }
        XCTAssertEqual(settled, 1)
        XCTAssertFalse(core.physicsAwake)
    }

    func testAChangedBodyDoesNotRestartAWorldThatWasStopped() throws {
        let (core, physics, _) = try dropped()
        physics.world.watchdog.clock = { 1000 }
        for _ in 0..<120 { _ = physics.advance(1.0 / 60) }
        XCTAssertTrue(physics.world.watchdog.paused)
        core.scene.bodiesChanged = true
        core.syncPhysics(trust: .app, fixedTicking: false) { _ in }
        XCTAssertTrue(physics.world.watchdog.paused)
        core.applyConfig(.record(["gust": .double(2)]), trust: .app) { _ in }
        XCTAssertFalse(physics.world.watchdog.paused)
    }

    func testNewWindKeepsASceneWithoutBodiesAwake() {
        let core = SceneRuntime3D()
        core.applyConfig(.record(["gust": .double(1)]), trust: .app) { _ in }
        XCTAssertFalse(core.physicsAwake)
        core.applyConfig(.record(["fields": .list([.record(["kind": .string("wind")])])]), trust: .app) { _ in }
        XCTAssertTrue(core.physicsAwake)
    }

    func testTickBudgetUsesSingleGameBudgetOnSceneDriver() throws {
        let document = try LoomCompiler.compile("""
        import g3d
        state budget = nil
        on check() { budget = g3d.tickBudget() }
        Scene3D(tickBudget: 1.5) { Mesh(.box).id("box") }
        """)
        let driver = SceneDriver3D(trust: .app, handlers: ["check"]) { _, _ in }
        let runtime = LoomRuntime(
            document: document,
            libraries: SceneDriver3D.installingPhysics(in: .standard, for: document, scenes: { [driver] }, redraw: {}),
            trust: .app
        )
        _ = runtime.flush()
        let root = try XCTUnwrap(runtime.root)
        root.frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        driver.sync(root)
        _ = runtime.handle("check", [])
        let record = try XCTUnwrap(runtime.value(of: "budget")?.asRecord)
        XCTAssertEqual(record["budgetMs"]?.asDouble ?? -1, 1.5, accuracy: 0.0001)
        XCTAssertEqual(driver.game.budget.budgetMs, 1.5, accuracy: 0.0001)
    }

    func testSelectTargetAndIsAttached() throws {
        let first = SceneRuntime3D()
        let second = SceneRuntime3D()
        let doc1 = try LoomCompiler.compile("Scene3D { Mesh(.box).id(\"alpha\") }")
        let doc2 = try LoomCompiler.compile("Scene3D { Mesh(.box).id(\"beta\") }")
        let rt1 = LoomRuntime(document: doc1, trust: .app)
        let rt2 = LoomRuntime(document: doc2, trust: .app)
        _ = rt1.flush()
        _ = rt2.flush()
        let root1 = try XCTUnwrap(rt1.root)
        let root2 = try XCTUnwrap(rt2.root)
        _ = first.scene.sync(root1)
        _ = second.scene.sync(root2)

        let picked = SceneRuntime3D.selectTarget(for: "g3d.position", [.string("beta")], in: [first, second], scene: \.scene)
        XCTAssertTrue(picked === second)
        let fallback = SceneRuntime3D.selectTarget(for: "g3d.position", [.string("missing")], in: [first, second], scene: \.scene)
        XCTAssertTrue(fallback === first)

        let child = try XCTUnwrap(root1.children.first)
        XCTAssertTrue(SceneRuntime3D.isAttached(child, to: root1))
        XCTAssertFalse(SceneRuntime3D.isAttached(child, to: root2))
    }
}
