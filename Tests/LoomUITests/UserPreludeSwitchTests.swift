import QuartzCore
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

extension UserPreludeTests {
    func skin(inset: Int, file: String) -> LoomScreenResolver.Skin {
        LoomScreenResolver.Skin(prelude: prelude.replacingOccurrences(of: "pageInset = 20", with: "pageInset = \(inset)"),
                                source: directory.appendingPathComponent("Skins/\(file).tgskin"),
                                isLocked: { _ in false }, replacement: { _ in nil }, failed: { _ in false })
    }

    func testSwitchStagesLateSubscribersBeyondTheRetentionBudget() throws {
        var active: LoomScreenResolver.Skin?
        LoomScreenResolver.activeSkin = { active }
        defer { LoomScreenResolver.activeSkin = nil }
        let store = LoomUserPrelude()
        store.retainedCount = 0
        var open: Set<String> = ["settings.main"]
        store.subscribedIDs = { open }
        let resolver = install(store)
        let main = try bundled("settings.main"), rows = try bundled("settings.rows")
        let next = skin(inset: 31, file: "alternate")
        let ready = expectation(description: "swap")
        let ticket = Progress(totalUnitCount: 1)
        store.prepareSwitch(next, cancelled: { ticket.isCancelled }) { _ in XCTFail("cancelled switch") }
        ticket.cancel()
        store.prepareSwitch(next, cancelled: { false }) { success in
            XCTAssertTrue(success)
            let before = store.counters.decodes
            XCTAssertNil(active)
            var revealed = false
            LoomView.replaceAppearance {
                XCTAssertTrue(CATransaction.disableActions())
                active = next
                store.componentsChanged()
                LoomView.afterAppearanceChange { revealed = true }
                XCTAssertEqual(resolver.resolve(id: "settings.main", bundled: main).1, .userPrelude(next.source))
                XCTAssertEqual(resolver.resolve(id: "settings.rows", bundled: rows).1, .userPrelude(next.source))
                XCTAssertFalse(revealed)
            }
            XCTAssertTrue(revealed)
            XCTAssertFalse(LoomView.isReplacingAppearance)
            XCTAssertEqual(store.counters.decodes, before)
            ready.fulfill()
        }
        open.insert("settings.rows")
        wait(for: [ready], timeout: 30)
        XCTAssertTrue(store.waitUntilIdle())
    }

    func testRevertingToTheLastSkinIsSkinnedOnTheFirstResolve() throws {
        var active: LoomScreenResolver.Skin? = skin(inset: 23, file: "first")
        let first = active
        LoomScreenResolver.activeSkin = { active }
        defer { LoomScreenResolver.activeSkin = nil }
        let store = LoomUserPrelude()
        let resolver = install(store)
        let main = try bundled("settings.main")
        XCTAssertEqual(text(resolver.resolve(id: "settings.main", bundled: main).0), "23")

        active = nil
        store.componentsChanged()
        XCTAssertTrue(store.waitUntilIdle())
        XCTAssertEqual(resolver.resolve(id: "settings.main", bundled: main).1, .bundled)
        let compiled = store.compiles

        active = first
        store.componentsChanged()
        let (document, origin) = resolver.resolve(id: "settings.main", bundled: main)
        XCTAssertEqual(origin, .userPrelude(first!.source), "the previous skin's copies come back before any warm-up")
        XCTAssertEqual(text(document), "23")
        XCTAssertTrue(store.waitUntilIdle())
        XCTAssertEqual(store.compiles, compiled, "nothing compiles again")
    }

    func testPreparedSkinIsSkinnedOnTheFirstResolveAfterItActivates() throws {
        let current = skin(inset: 23, file: "first")
        let next = skin(inset: 31, file: "second")
        var active: LoomScreenResolver.Skin? = current
        LoomScreenResolver.activeSkin = { active }
        defer { LoomScreenResolver.activeSkin = nil }
        let store = LoomUserPrelude()
        store.subscribedIDs = { ["settings.main"] }
        let resolver = install(store)
        let main = try bundled("settings.main")
        XCTAssertFalse(store.isPrepared(next))

        let ready = expectation(description: "prepared")
        store.prepare(next, within: 30) { ready.fulfill() }
        wait(for: [ready], timeout: 30)
        XCTAssertTrue(store.waitUntilIdle())
        XCTAssertTrue(store.isPrepared(next))
        XCTAssertEqual(text(resolver.resolve(id: "settings.main", bundled: main).0), "23", "preparing never changes what the current skin shows")

        store.subscribedIDs = { ["settings.main", "settings.rows"] }
        XCTAssertFalse(store.isPrepared(next), "a screen opened since then isn't prepared yet")
        let compiled = store.compiles
        let more = expectation(description: "prepared again")
        store.prepare(next, within: 30) { more.fulfill() }
        wait(for: [more], timeout: 30)
        XCTAssertTrue(store.waitUntilIdle())
        XCTAssertTrue(store.isPrepared(next))
        XCTAssertEqual(store.compiles, compiled + 1, "only the newly opened screen compiles")

        active = next
        store.componentsChanged()
        let (document, origin) = resolver.resolve(id: "settings.main", bundled: main)
        XCTAssertEqual(origin, .userPrelude(next.source))
        XCTAssertEqual(text(document), "31")
        XCTAssertEqual(resolver.resolve(id: "settings.rows", bundled: try bundled("settings.rows")).1, .userPrelude(next.source))
        XCTAssertTrue(store.waitUntilIdle())
        XCTAssertEqual(text(resolver.resolve(id: "settings.rows", bundled: try bundled("settings.rows")).0), "14")
    }

    func testStashedSkinsAreBounded() throws {
        var active: LoomScreenResolver.Skin?
        LoomScreenResolver.activeSkin = { active }
        defer { LoomScreenResolver.activeSkin = nil }
        let store = LoomUserPrelude()
        store.stashedCount = 2
        _ = install(store)
        for inset in 21...25 {
            active = skin(inset: inset, file: "s\(inset)")
            store.componentsChanged()
            XCTAssertTrue(store.waitUntilIdle())
        }
        XCTAssertEqual(store.stashedKeys.count, 2)
    }

    func testADebugRelaunchAfterARebuildShowsTheLastCopiesUntilTheWarmUpReplacesThem() throws {
        activateSkin(inset: 23)
        defer { LoomScreenResolver.activeSkin = nil }
        _ = install(LoomUserPrelude())
        let main = try bundled("settings.main")

        let store = LoomUserPrelude()
        store.restoresStaleLaunchIndex = true
        let resolver = self.resolver(store)
        let folder: URL? = cacheDirectory
        store.install(resolver: resolver, abi: "abi-2", cacheDirectory: folder, servedKey: { [weak self] in self?.served[$0] ?? "" },
                      screens: { [weak self] completion in completion(self?.screens()) }, warm: false)
        XCTAssertTrue(store.isPrimed)
        XCTAssertEqual(resolver.resolve(id: "settings.main", bundled: main).1, .userPrelude(skinFile), "the first frame takes the last build's copy")
        store.refresh()
        XCTAssertTrue(store.waitUntilIdle())
        XCTAssertGreaterThan(store.compiles, 0, "the warm-up compiles again for the new build")
        let (document, origin) = resolver.resolve(id: "settings.main", bundled: main)
        XCTAssertEqual(origin, .userPrelude(skinFile))
        XCTAssertEqual(text(document), "23")
        XCTAssertTrue(relaunch(abi: "abi-2").0.isPrimed, "the new build's index replaced the old one")
    }

    func testAnOfficialSkinKeepsTheSensitiveActionsOfUnprotectedScreensOnly() throws {
        func official(protecting protected: Set<String>) -> LoomScreenResolver.Skin {
            LoomScreenResolver.Skin(prelude: prelude.replacingOccurrences(of: "pageInset = 20", with: "pageInset = 27"),
                                    protectedPrelude: prelude.replacingOccurrences(of: "pageInset = 20", with: "pageInset = 27"),
                                    source: directory.appendingPathComponent("Skins/desk.tgskin"), isLocked: { _ in false },
                                    isProtected: { protected.contains($0) }, replacement: { _ in nil }, failed: { _ in false }, official: true)
        }
        var active = official(protecting: [])
        LoomScreenResolver.activeSkin = { active }
        defer { LoomScreenResolver.activeSkin = nil }
        let store = LoomUserPrelude()
        let resolver = install(store)
        let player = try bundled("player")
        let (document, origin) = resolver.resolve(id: "player", bundled: player)
        XCTAssertEqual(origin, .userPrelude(active.source), "the official skin keeps the screen's own sign-out action")
        XCTAssertEqual(text(document), "27")

        active = official(protecting: ["player"])
        store.componentsChanged()
        XCTAssertTrue(store.waitUntilIdle())
        guard case let .userPreludeFallback(_, reason) = resolver.resolve(id: "player", bundled: player).1 else { return XCTFail("a protected screen still refuses it") }
        XCTAssertTrue(reason.contains("host.logout"), reason)

        let imported = LoomScreenResolver.Skin(prelude: prelude.replacingOccurrences(of: "pageInset = 20", with: "pageInset = 29"),
                                               source: directory.appendingPathComponent("Skins/mine.tgskin"), isLocked: { _ in false },
                                               replacement: { _ in nil }, failed: { _ in false })
        LoomScreenResolver.activeSkin = { imported }
        store.componentsChanged()
        XCTAssertTrue(store.waitUntilIdle())
        guard case .userPreludeFallback = resolver.resolve(id: "player", bundled: player).1 else { return XCTFail("an imported skin never keeps it") }
    }
}
