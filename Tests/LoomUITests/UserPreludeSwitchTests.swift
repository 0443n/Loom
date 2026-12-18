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

        active = next
        store.componentsChanged()
        let (document, origin) = resolver.resolve(id: "settings.main", bundled: main)
        XCTAssertEqual(origin, .userPrelude(next.source))
        XCTAssertEqual(text(document), "31")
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
}
