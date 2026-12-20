import XCTest
import LoomNavigation

final class NavigationStackTests: XCTestCase {
    private final class Screen {}

    func testSectionsKeepSelectionByIdentity() {
        let pages = [Screen(), Screen(), Screen()]
        var stack = LoomSectionStack<Screen>()
        stack.insert(pages[0], at: 0)
        stack.insert(pages[1], at: 1)
        stack.select(1)
        stack.insert(pages[2], at: 0)
        XCTAssertEqual(stack.selectedIndex, 2)
        stack.move(from: 2, to: 1)
        XCTAssertTrue(stack.items[stack.selectedIndex] === pages[1])
        XCTAssertTrue(stack.remove(at: 1) === pages[1])
        XCTAssertTrue(stack.items[stack.selectedIndex] === pages[0])
        _ = stack.remove(at: 1)
        XCTAssertEqual(stack.selectedIndex, 0)
    }

    func testReplacementAndPopNeverDuplicateTheRoot() {
        let root = Screen(), chat = Screen(), settings = Screen(), child = Screen()
        let nav = LoomNavigationController(root: root)
        nav.push(chat)
        nav.push(settings)
        nav.push(child)
        nav.push(settings)
        XCTAssertTrue(nav.previous === child)
        XCTAssertEqual(nav.screens.count, 4)
        XCTAssertTrue(nav.pop() === settings)
        XCTAssertTrue(nav.replace(with: chat, above: root).first === child)
        nav.setRoot(settings)
        XCTAssertTrue(nav.previous === settings)
        XCTAssertTrue(nav.popToRoot().first === chat)
        XCTAssertNil(nav.pop())
        XCTAssertTrue(nav.screens.first === settings)
    }
}
