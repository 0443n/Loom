import XCTest
import LoomCore
@testable import LoomCompiler

final class ComponentContractTests: XCTestCase {
    private let pill = """
    component Pill(title, tint = "accent") {
        Button { Text(title).color(tint) }.onTap { emit("pick", title) }.id("pill").accessibility(title, role: "button")
    }
    """

    private func contract(version: Int = 1, protected: Bool = false) -> LoomComponentContract {
        LoomComponentContract(name: "Pill", family: "test", version: version, summary: "A pill", parameters: ["title", "tint"],
                              events: ["pick": [1]], ids: ["pill"], roles: ["button"], protected: protected, sample: "title: \"Hi\"")
    }

    private func compose(_ layers: [LoomSkinLayer], protected: Bool = false, version: Int = 1) -> LoomSkinComposition {
        LoomSkinComposer.compose(prelude: pill, protectedPrelude: pill, contracts: ["Pill": contract(version: version, protected: protected)],
                                 definition: { $0 == "Pill" ? self.pill : nil }, layers: layers, legacy: { _, _ in "" })
    }

    private func layer(_ id: String, _ body: String, official: Bool = false, version: Int = 1) -> LoomSkinLayer {
        LoomSkinLayer(id: id, official: official, components: ["Pill": "component Pill(title, tint = \"accent\") {\n" + body + "\n}"], versions: ["Pill": version])
    }

    func testAnImplementationKeepingTheContractReplacesTheBuiltIn() throws {
        let result = compose([layer("desk", #"Button { Text(title).font(size: 14, weight: "bold") }.onTap { emit("pick", title) }.id("pill").accessibility(title, role: "button")"#)])
        XCTAssertEqual(result.failures, [:])
        XCTAssertEqual(result.implementations, ["Pill": "desk"])
        XCTAssertNil(result.protectedPrelude)
        let document = try LoomCompiler.compile("Pill(title: \"Go\")", prelude: LoomCompiler.PreparedPrelude(result.prelude), libraries: LoomLibraries(), trust: .user)
        XCTAssertNil(contract().violation(in: document))
    }

    func testChangedParametersAnExtraEventOrALostIdFallBackToTheBuiltIn() {
        let renamed = LoomSkinLayer(id: "desk", official: false, components: ["Pill": "component Pill(label, tint = \"accent\") { Text(label) }"], versions: ["Pill": 1])
        XCTAssertNotNil(compose([renamed]).failures["component.Pill"])
        let extraEvent = compose([layer("desk", #"Button { Text(title) }.onTap { emit("steal", title) }.id("pill").accessibility(title, role: "button")"#)])
        XCTAssertTrue(extraEvent.failures["component.Pill"]?.contains("steal") == true)
        XCTAssertEqual(extraEvent.prelude, pill)
        let lostId = compose([layer("desk", #"Button { Text(title) }.onTap { emit("pick", title) }.accessibility(title, role: "button")"#)])
        XCTAssertTrue(lostId.failures["component.Pill"]?.contains("element id pill") == true)
        let lostRole = compose([layer("desk", #"Button { Text(title) }.onTap { emit("pick", title) }.id("pill")"#)])
        XCTAssertTrue(lostRole.failures["component.Pill"]?.contains("accessibility role button") == true)
    }

    func testAWrongContractVersionOrAStateSlotIsRefused() {
        XCTAssertTrue(compose([layer("desk", "Text(title)", version: 2)]).failures["component.Pill"]?.contains("version 2") == true)
        let stateful = LoomSkinLayer(id: "desk", official: false, components: ["Pill": "component Pill(title, tint = \"accent\") { Text(title) }\nstate x = 1"], versions: ["Pill": 1])
        XCTAssertNotNil(compose([stateful]).failures["component.Pill"])
    }

    func testAnIfAtTheRootIsRefusedWhenTheBuiltInHasOneRootView() {
        let branching = compose([layer("desk", #"if title == "" { Text("x") } else { Text(title) }"#)])
        XCTAssertTrue(branching.failures["component.Pill"]?.contains("one root view") == true)
        XCTAssertNotNil(compose([layer("desk", "Group { BuiltIn() }")]).failures["component.Pill"])
    }

    func testInheritedRootKeepsSkinAndCallerModifiersOnTheButton() throws {
        let result = compose([layer("base", "BuiltIn()"), layer("child", "BuiltIn().opacity(0.3)")])
        XCTAssertEqual(result.failures, [:])
        let document = try LoomCompiler.compile(#"Pill(title: "Go").offset(x: 7, y: 3).id("apply")"#,
                                                prelude: LoomCompiler.PreparedPrelude(result.prelude), libraries: LoomLibraries(), trust: .user)
        let root = document.nodes[Int(document.root)]
        XCTAssertEqual(root.kind, .button)
        XCTAssertEqual(root.props.first { $0.key == .opacity }?.value, .constant(.double(0.3)))
        XCTAssertEqual(root.props.first { $0.key == .id }?.value, .constant("apply"))
        XCTAssertTrue(root.props.contains { $0.key == .offsetX })
        XCTAssertTrue(root.props.contains { $0.key == .offsetY })
    }

    func testBuiltInExpandsToTheNextImplementationDownTheChain() throws {
        let base = layer("base", #"VStack { BuiltIn() }"#, official: true)
        let child = layer("child", #"ZStack { BuiltIn() }"#)
        let result = compose([base, child])
        XCTAssertEqual(result.failures, [:])
        XCTAssertEqual(result.implementations, ["Pill": "child"])
        let outer = try XCTUnwrap(result.prelude.range(of: "ZStack { Group {"))
        let inner = try XCTUnwrap(result.prelude.range(of: "VStack { Group {", range: outer.upperBound..<result.prelude.endIndex))
        XCTAssertNotNil(result.prelude.range(of: "emit(\"pick\", title)", range: inner.upperBound..<result.prelude.endIndex))
        XCTAssertEqual(LoomComponentContracts.builtInCalls(in: #"Text("BuiltIn()") // BuiltIn()"#).count, 0)
        let thrice = compose([layer("desk", "VStack { BuiltIn()\nBuiltIn()\nBuiltIn() }")])
        XCTAssertNotNil(thrice.failures["component.Pill"])
    }

    func testProtectedContractsTakeOnlyOfficialLayersAndReachTheProtectedPrelude() {
        let body = #"Button { Text(title).font(size: 14, weight: "bold") }.onTap { emit("pick", title) }.id("pill").accessibility(title, role: "button")"#
        let community = compose([layer("user", body)], protected: true)
        XCTAssertTrue(community.failures["component.Pill"]?.contains("official") == true)
        XCTAssertNil(community.protectedPrelude)
        XCTAssertEqual(community.prelude, pill)
        let official = compose([layer("desk", body, official: true), layer("user", "Text(title)")], protected: true)
        XCTAssertEqual(official.implementations, ["Pill": "desk"])
        XCTAssertNotNil(official.failures["component.Pill"])
        XCTAssertNotNil(official.protectedPrelude)
        XCTAssertTrue(official.protectedPrelude?.contains("weight: \"bold\"") == true)
    }

    func testScreenContractsCompareOnlyTheEventsTheHostSees() throws {
        let handled = try LoomCompiler.compile("""
        on dismiss() { }
        Button { Text("A") }.onTap { emit("primary") }
        """, libraries: LoomLibraries(), trust: .user)
        let restyled = try LoomCompiler.compile("""
        on dismiss() { }
        VStack {
            Button { Text("A") }.onTap { emit("primary") }
            Button { Text("Cancel") }.onTap { emit("dismiss") }
        }
        """, libraries: LoomLibraries(), trust: .user)
        let leaking = try LoomCompiler.compile("""
        on dismiss() { }
        Button { Text("A") }.onTap {
            emit("primary")
            emit("other")
        }
        """, libraries: LoomLibraries(), trust: .user)
        XCTAssertTrue(LoomScreenContract(handled).accepts(LoomScreenContract(restyled)))
        XCTAssertFalse(LoomScreenContract(handled).accepts(LoomScreenContract(leaking)))
    }
}
