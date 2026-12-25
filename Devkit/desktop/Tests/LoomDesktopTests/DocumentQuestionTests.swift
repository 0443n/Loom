@testable import LoomDesktop
@testable import LoomRenderer
import LoomCore
import LoomUI
import XCTest

final class DocumentQuestionTests: DocumentMenuCase {
    private var question: DocumentQuestion? { Desktop.documents?.top as? DocumentQuestion }
    private let action = #"ui.confirm("agreed", "Log out", "Are you sure?", "Log Out", true)"#
    private let awaited = #"let agreed = await ui.confirm("Delete", "Delete 3 files?"); emit("answer", agreed)"#

    override func setUpWithError() throws {
        try super.setUpWithError()
        LoomStandardLibrary.reduceMotionOverride = true
        try """
        [{"name": "ui", "summary": "Host", "functions": [
          {"name": "confirm", "summary": "Ask", "kind": "action", "access": "user", "parameters": ["event", "title", "text", "ok", "destructive", "cancel"], "parameterTypes": ["string", "string?", "string", "string", "bool", "string"], "optional": 3},
          {"name": "confirm", "summary": "Ask", "kind": "async", "access": "user", "parameters": ["title", "text", "ok", "destructive", "cancel"], "parameterTypes": ["string?", "string", "string", "bool", "string"], "optional": 3, "returnType": "bool"}
        ]}]
        """.write(to: folder.appendingPathComponent("TelegramLibraries.json"), atomically: true, encoding: .utf8)
    }

    private func ask(_ call: String, rightToLeft: Bool = false) throws {
        events = []
        try open("""
        on agreed() { emit("agreed") }
        on key(name) { emit("key", name) }
        VStack(spacing: 0) {
            Rect().frame(width: 200, height: 60).onTap { \(call) }.accessibility("Ask", role: "button").id("ask")
            Rect().fillWidth().fillHeight().onTap { emit("below") }.accessibility("Below", role: "button")
        }
        """, rightToLeft: rightToLeft)
        try tap("ask")
        rest(0.05)
        XCTAssertNotNil(question)
    }

    private var nodes: [Access.Node] { Desktop.documents?.stage.screen.accessNodes().filter { !$0.label.isEmpty } ?? [] }
    private func area(_ label: String) throws -> CGRect { try XCTUnwrap(nodes.first { $0.label == label }, label).frame }

    private func choose(_ label: String) throws {
        let frame = try area(label)
        click(CGPoint(x: frame.midX, y: frame.midY))
    }

    func testTheButtonRunsTheHandlerAndCancelDoesNot() throws {
        try ask(action)
        try choose("Log Out")
        XCTAssertNil(question)
        XCTAssertEqual(delivered(), ["agreed"])
        try ask(action)
        try choose("Cancel")
        XCTAssertNil(question)
        XCTAssertEqual(delivered(), [])
    }

    func testTheAnswerComesBackToTheDocument() throws {
        for (label, answer) in [("OK", "answer true"), ("Cancel", "answer false")] {
            try ask(awaited)
            XCTAssertEqual(delivered(), [])
            try choose(label)
            XCTAssertEqual(delivered(), [answer])
        }
    }

    func testAScreenReaderReadsOnlyTheQuestionAndAnswers() throws {
        for (label, answer) in [("Cancel", "answer false"), ("OK", "answer true")] {
            try ask(awaited)
            XCTAssertEqual(nodes.map(\.label), ["Delete", "Delete 3 files?", "Cancel", "OK"])
            XCTAssertEqual(nodes.map(\.role), [.text, .text, .button, .button])
            let button = try XCTUnwrap(nodes.first { $0.label == label })
            button.screen?.perform(button, .press, value: .nan, text: "")
            draw()
            XCTAssertNil(question)
            XCTAssertEqual(delivered(), [answer])
            XCTAssertEqual(nodes.map(\.label), ["Ask", "Below"])
        }
    }

    func testTheKeyboardAnswersButNotAHeldReturnKey() throws {
        for (key, answer) in [("enter", "answer true"), ("escape", "answer false")] {
            try ask(awaited)
            try keys("enter", modifiers: 32)
            XCTAssertNotNil(question)
            XCTAssertEqual(delivered(), [])
            try keys(key)
            XCTAssertNil(question)
            XCTAssertEqual(delivered(), [answer])
        }
    }

    func testReturnPressesTheButtonThatTabReached() throws {
        for (tabs, focus, answer) in [(1, "Cancel", "answer false"), (2, "OK", "answer true")] {
            for key in ["enter", "space"] {
                try ask(awaited)
                for _ in 0..<tabs { try keys("tab") }
                XCTAssertEqual(nodes.filter(\.focused).map(\.label), [focus])
                try keys(key)
                XCTAssertNil(question)
                XCTAssertEqual(delivered(), [answer], "\(focus), \(key)")
            }
        }
    }

    func testNothingBelowIsReachedAndAClickOutsideKeepsTheQuestion() throws {
        try ask(action)
        let asked = question
        click(CGPoint(x: 5, y: size.height - 5))
        try keys("down", "space")
        type("a")
        XCTAssertTrue(question === asked)
        XCTAssertEqual(delivered(), [])
        let ok = try area("Log Out")
        for (kind, x) in [(1, Float(ok.midX)), (2, 5)] as [(UInt32, Float)] { mouse(kind, x, Float(ok.midY), 0, 1, 0) }
        draw()
        XCTAssertTrue(question === asked)
        XCTAssertEqual(delivered(), [])
    }

    func testTheQuestionStaysInTheMiddleOfAResizedWindow() throws {
        try ask(action)
        for (width, height) in [(400.0, 300.0), (640, 300), (200, 300), (400, 160)] {
            size = CGSize(width: width, height: height)
            draw()
            draw()
            let frame = try XCTUnwrap(question).frame
            XCTAssertEqual(frame.midX, width / 2, accuracy: 1)
            XCTAssertEqual(frame.midY, height / 2, accuracy: 1)
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(frame), "\(frame)")
            for label in ["Cancel", "Log Out"] { XCTAssertTrue(frame.contains(try area(label)), "\(label) in \(size)") }
        }
    }

    func testTheButtonsShareARowOrStandBelowEachOther() throws {
        for mirrored in [false, true] {
            try ask(action, rightToLeft: mirrored)
            let (ok, cancel) = try (area("Log Out"), area("Cancel"))
            XCTAssertEqual(ok.midY, cancel.midY, accuracy: 0.5)
            XCTAssertEqual(ok.width, cancel.width, accuracy: 0.5)
            XCTAssertEqual(ok.minX > cancel.maxX, !mirrored)
        }
        let long = Array(repeating: "You will not receive new messages.", count: 6).joined(separator: " ")
        try ask(#"ui.confirm("agreed", "Leave the group?", "\#(long)", "Leave this group now", false, "Stay a while longer")"#)
        let (ok, cancel, text) = try (area("Leave this group now"), area("Stay a while longer"), area(long))
        XCTAssertGreaterThan(cancel.minY, ok.maxY)
        XCTAssertEqual(ok.width, 240, accuracy: 0.5)
        XCTAssertGreaterThan(ok.minY, text.maxY)
        XCTAssertGreaterThan(text.height, 40)
    }

    func testAMissingTitleIsTheNameOfTheWindow() throws {
        try ask(#"ui.confirm("agreed", null, "Are you sure?")"#)
        XCTAssertEqual(nodes.map(\.label), [Desktop.documents?.window.title, "Are you sure?", "Cancel", "OK"])
    }

    func testASwipeLeavesThePageUnderAQuestionAlone() throws {
        try ask(awaited)
        let first = try XCTUnwrap(page), next = try Screen(Options([path("page"), "--prelude", folder.appendingPathComponent("prelude.loom").path]))
        XCTAssertTrue(Desktop.close())
        try Desktop.show(next, from: first)
        rest(0.05)
        XCTAssertTrue(DocumentQuestion.ask([.string("Delete?"), .string("It can't be undone.")], from: next) { _ in })
        draw()
        Desktop.screen?.clock.uptime = { 0 }
        func swipe() {
            for dx in [5, 120, 120] as [Float] { scroll(200, 300, dx, 0, true); draw(after: 0.05) }
            _ = Desktop.stage?.endScroll(.ended)
            for _ in 0..<3 { draw(after: 0.5) }
        }
        swipe()
        XCTAssertNotNil(question)
        XCTAssertTrue(Desktop.close())
        XCTAssertTrue(Desktop.layers.last?.screen === next)
        swipe()
        XCTAssertTrue(isAtHome)
    }

    func testAQuestionThatIsClosedFromOutsideIsANo() throws {
        try ask(awaited)
        XCTAssertTrue(Desktop.close())
        XCTAssertEqual(delivered(), ["answer false"])
    }
}
