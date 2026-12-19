import AppKit
import XCTest
import LoomCompiler
import LoomCore
@testable import LoomUI

final class SearchTests: XCTestCase {
    func run(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    func make() -> (NSWindow, LoomSearchView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let image = CGContext(data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        let clear = CGContext(data: nil, width: 26, height: 26, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        let style = LoomSearchView.Style(background: CGColor(gray: 0.9, alpha: 1), searchImage: image, clearImage: clear, placeholder: "Search", textColor: .black, placeholderColor: .gray)
        let view = LoomSearchView(frame: NSRect(x: 10, y: 10, width: 300, height: 30), style: style)
        window.contentView!.addSubview(view)
        return (window, view)
    }

    func testIdleCentresThePlaceholderAndFocusSlidesTheEditorWithIt() throws {
        let (w, v) = make()
        let idle = v.field.holder.frame
        XCTAssertEqual(idle.minX, ((300 - idle.width) / 2).rounded())
        XCTAssertEqual(v.field.clear.frame, v.field.clearFrame(scale: v.field.scale))
        XCTAssertEqual(v.field.clearFrame(scale: 2), NSRect(x: 277, y: 8.5, width: 13, height: 13))
        XCTAssertEqual(v.field.clearFrame(scale: 1), NSRect(x: 277, y: 9, width: 13, height: 13))
        XCTAssertTrue(v.field.clear.isHidden)
        var states: [LoomSearchView.State] = []
        v.onState = { state, _, _ in states.append(state) }
        v.change(state: .focus, animated: true)
        XCTAssertEqual(v.field.holder.frame.minX, 10)
        let promptSlide = try XCTUnwrap(v.field.holder.animation(forKey: "search.slide") as? CABasicAnimation)
        let editorSlide = try XCTUnwrap(v.field.input?.layer?.animation(forKey: "search.slide") as? CABasicAnimation)
        for slide in [promptSlide, editorSlide] {
            XCTAssertEqual(slide.keyPath, "transform.translation.x")
            XCTAssertEqual(slide.fromValue as? CGFloat, idle.minX - v.field.holder.frame.minX)
            XCTAssertEqual(slide.toValue as? CGFloat, 0)
            XCTAssertEqual(slide.duration, 0.2, accuracy: 0.0001)
            XCTAssertEqual(slide.timingFunction, CAMediaTimingFunction(name: .easeOut))
        }
        let fade = v.field.clear.animation(forKey: "opacity") as? CASpringAnimation
        XCTAssertEqual(fade?.mass, 3)
        XCTAssertEqual(Double(fade?.duration ?? 0) / Double(fade?.speed ?? 1), 0.3, accuracy: 0.0001)
        XCTAssertFalse(v.field.clear.isHidden)
        XCTAssertEqual(v.field.scroll?.frame, NSRect(x: 33, y: 7, width: 239, height: 21))
        v.field.cancel(false)
        XCTAssertNil(v.field.input?.layer?.animation(forKey: "search.slide"))
        XCTAssertEqual(states, [.focus, .none])
        XCTAssertEqual(v.field.holder.frame, idle)
        w.close()
    }

    func testHostPrimaryPointerCanConsumeControlClickBeforeTheDefaultMenu() throws {
        let document = try Document(data: LoomCompiler.compile("""
        Rect().frame(width: 80, height: 30).fill(.text).onMenu { emit("menu") }
        """).encoded())
        let (window, _) = make()
        defer { window.close() }
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: 80, height: 30))
        window.contentView = view
        view.updateNow()
        var events: [String] = []
        view.onEmit = { action, _ in events.append(action) }
        let point = CGPoint(x: 20, y: 15)

        func controlClick() throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [.control],
                                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                            eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
                switch type {
                case .leftMouseDown: view.mouseDown(with: event)
                case .leftMouseDragged: view.mouseDragged(with: event)
                default: view.mouseUp(with: event)
                }
            }
        }

        try controlClick()
        XCTAssertEqual(events, ["menu"])
        view.onHostPrimaryPointer = { _, _ in false }
        try controlClick()
        XCTAssertEqual(events, ["menu", "menu"])
        var intercepted: [NSEvent.EventType] = []
        view.onHostPrimaryPointer = { event, location in
            XCTAssertTrue(event.modifierFlags.contains(.control))
            XCTAssertEqual(location, point)
            intercepted.append(event.type)
            return true
        }
        try controlClick()
        XCTAssertEqual(events, ["menu", "menu"])
        XCTAssertEqual(intercepted, [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
    }

    func testTextHidesThePlaceholderAndClearSearchEmptiesBeforeClosing() {
        let (w, v) = make()
        var texts: [String] = []
        v.onText = { texts.append($0) }
        v.change(state: .focus, animated: false)
        v.setString("hello\n")
        XCTAssertEqual(v.query, "hello")
        XCTAssertTrue(v.field.placeholder.isHidden)
        v.field.cancelSearch()
        XCTAssertEqual(v.query, "")
        XCTAssertEqual(v.state, .focus)
        XCTAssertFalse(v.field.placeholder.isHidden)
        v.field.cancelSearch()
        XCTAssertEqual(v.state, .none)
        XCTAssertEqual(texts.last, "")
        w.close()
    }

    func testEscapeClearsAndCloses() {
        let (w, v) = make()
        v.change(state: .focus, animated: false)
        v.setString("x")
        XCTAssertTrue(v.field.textView(v.field.input!, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertEqual(v.state, .none)
        XCTAssertEqual(v.query, "")
        w.close()
    }

    func testNewlinesAreRejected() {
        let (w, v) = make()
        v.change(state: .focus, animated: false)
        XCTAssertFalse(v.field.textView(v.field.input!, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementString: "\n"))
        XCTAssertFalse(v.field.textView(v.field.input!, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementString: " "))
        XCTAssertTrue(v.field.textView(v.field.input!, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementString: "a"))
        w.close()
    }

    func testTheInputIsAHiddenTextKit1ViewCreatedWhenTheFieldIsInstalled() {
        let (w, v) = make()
        let field = LoomSearchField(frame: NSRect(x: 0, y: 0, width: 300, height: 30), style: v.style)
        XCTAssertNil(field.input)
        XCTAssertNotNil(v.field.input)
        XCTAssertTrue(v.field.scroll?.isHidden == true)
        if #available(macOS 12.0, *) { XCTAssertNil(v.field.input?.textLayoutManager) }
        w.close()
    }

    func testLoadingShowsTheSpinnerInPlaceOfClearOnlyWhileFocused() {
        let (w, v) = make()
        v.field.isLoading = true
        XCTAssertTrue(v.field.spinner.isHidden)
        v.change(state: .focus, animated: false)
        v.setString("abc")
        XCTAssertFalse(v.field.spinner.isHidden)
        XCTAssertTrue(v.field.clear.isHidden)
        XCTAssertNotNil(v.field.spinner.animation(forKey: "spin"))
        XCTAssertEqual(v.field.spinner.frame, NSRect(x: 274, y: 6, width: 18, height: 18))
        v.field.isLoading = false
        XCTAssertTrue(v.field.spinner.isHidden)
        XCTAssertNil(v.field.spinner.animation(forKey: "spin"))
        XCTAssertFalse(v.field.clear.isHidden)
        v.field.isLoading = true
        v.field.cancel(false)
        XCTAssertTrue(v.field.spinner.isHidden)
        XCTAssertTrue(v.field.clear.isHidden)
        w.close()
    }

    func testClickingTheSpinnerClearsTheQuery() {
        let (w, v) = make()
        v.change(state: .focus, animated: false)
        v.setString("abc")
        v.field.isLoading = true
        let p = v.convert(NSPoint(x: v.field.spinnerFrame.midX, y: v.field.spinnerFrame.midY), to: nil)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: p, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        v.mouseDown(with: down)
        v.mouseUp(with: up)
        XCTAssertEqual(v.query, "")
        XCTAssertEqual(v.state, .focus)
        w.close()
    }

    func testSnapshotsFollowStateQueryAndResponder() {
        let (w, v) = make()
        var snapshots: [LoomSearchField.Snapshot] = []
        v.field.onSnapshot = { snapshots.append($0) }
        v.change(state: .focus, animated: false)
        v.setString(" hi ")
        v.setString(" hi ")
        v.field.cancel(false)
        XCTAssertEqual(snapshots.map(\.state), [.focus, .focus, .none])
        XCTAssertEqual(snapshots.map(\.query), ["", "hi", ""])
        XCTAssertEqual(snapshots.map(\.responder), [true, true, false])
        XCTAssertEqual(v.field.snapshot, LoomSearchField.Snapshot(state: .none, query: "", responder: false))
        w.close()
    }

    func testResigningAnEmptyFieldClosesItAndReportsTheResponder() {
        let (w, v) = make()
        var responder: [Bool] = []
        v.field.onResponder = { responder.append($0) }
        w.makeFirstResponder(v.field.input!)
        XCTAssertEqual(v.state, .focus)
        w.makeFirstResponder(nil)
        XCTAssertEqual(v.state, .none)
        XCTAssertEqual(responder, [true, false])
        w.makeFirstResponder(v.field.input!)
        v.setString("q")
        w.makeFirstResponder(nil)
        XCTAssertEqual(v.state, .focus)
        w.close()
    }

    func testClickingTheMagnifierRefocusesANonemptyField() throws {
        let (window, search) = make()
        defer { window.close() }
        let input = try XCTUnwrap(search.field.input)
        let point = search.convert(NSPoint(x: search.field.holder.frame.midX, y: search.field.holder.frame.midY), to: nil)

        func click(_ point: NSPoint) throws {
            let down = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            let up = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
            search.mouseDown(with: down)
            search.mouseUp(with: up)
        }

        try click(point)
        XCTAssertTrue(window.firstResponder === input)
        search.setString("bridge")
        let other = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 24))
        window.contentView?.addSubview(other)
        XCTAssertTrue(window.makeFirstResponder(other))
        XCTAssertEqual(search.state, .focus)
        XCTAssertFalse(search.isResponder)

        let magnifier = search.convert(NSPoint(x: search.field.holder.frame.minX + 8, y: search.field.holder.frame.midY), to: nil)
        try click(magnifier)
        XCTAssertTrue(window.firstResponder === input)
        XCTAssertTrue(search.isResponder)
        XCTAssertEqual(search.query, "bridge")

        let clear = search.convert(NSPoint(x: search.field.clear.frame.midX, y: search.field.clear.frame.midY), to: nil)
        try click(clear)
        XCTAssertEqual(search.query, "")
    }

    func testScrollWheelGoesToTheHostWhenSet() {
        let (w, v) = make()
        var scrolled = 0
        v.field.onScroll = { _ in scrolled += 1 }
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:))!
        v.scrollWheel(with: event)
        XCTAssertEqual(scrolled, 1)
        w.close()
    }

    func testSettingTheValueThroughAccessibilityRunsTheSearchWithNewlinesAsSpaces() throws {
        let (w, v) = make()
        var texts: [String] = []
        var states: [LoomSearchView.State] = []
        v.onText = { texts.append($0) }
        v.onState = { state, _, _ in states.append(state) }
        XCTAssertTrue(v.isAccessibilityElement())
        XCTAssertTrue(v.isAccessibilitySelectorAllowed(#selector(NSView.setAccessibilityValue(_:))))
        v.setAccessibilityValue("folders")
        XCTAssertEqual(states, [.focus])
        XCTAssertEqual(v.query, "folders")
        XCTAssertEqual(texts.last, "folders")
        XCTAssertFalse(v.isAccessibilityElement())
        let input = try XCTUnwrap(v.field.input)
        input.setAccessibilityValue("pass\ncode")
        XCTAssertEqual(input.string, "pass code")
        XCTAssertEqual(texts.last, "pass code")
        input.accessibilitySetValue("lock", forAttribute: .value)
        XCTAssertEqual(texts.last, "lock")
        input.setAccessibilityValue(NSAttributedString(string: "a\nb\n"))
        XCTAssertEqual(input.string, "a b ")
        XCTAssertEqual(texts.last, "a b")
        XCTAssertEqual(input.accessibilityRole(), .textField)
        XCTAssertEqual(input.accessibilitySubrole(), .searchField)
        w.close()
    }

    func testSettingTheValueOnAnUnfocusedInputRunsTheSearch() {
        let (w, v) = make()
        var texts: [String] = []
        v.onText = { texts.append($0) }
        v.field.textInput.setAccessibilityValue("pass\ncode")
        XCTAssertEqual(v.query, "pass code")
        XCTAssertEqual(texts, ["pass code"])
        w.close()
    }

    func testAccessibilityFocusOpensAnIdleField() {
        let (w, v) = make()
        v.setAccessibilityFocused(true)
        XCTAssertEqual(v.state, .focus)
        w.close()
    }

    func testPasteTurnsNewlinesIntoSpacesAtTheSelection() throws {
        let (w, v) = make()
        let saved = NSPasteboard.general.string(forType: .string)
        defer {
            NSPasteboard.general.clearContents()
            if let saved { NSPasteboard.general.setString(saved, forType: .string) }
        }
        var texts: [String] = []
        v.onText = { texts.append($0) }
        v.change(state: .focus, animated: false)
        v.setString("abcd")
        let input = try XCTUnwrap(v.field.input)
        input.setSelectedRange(NSRange(location: 1, length: 2))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("x\ny", forType: .string)
        input.paste(nil)
        XCTAssertEqual(v.query, "ax yd")
        XCTAssertEqual(texts.last, "ax yd")
        XCTAssertEqual(input.selectedRange(), NSRange(location: 4, length: 0))
        w.close()
    }

    func testTokensShiftTheTextAndKeepAnEmptyFieldOpen() throws {
        let (w, v) = make()
        v.change(state: .focus, animated: false)
        let scroll = try XCTUnwrap(v.field.scroll?.frame)
        let placeholder = v.field.placeholder.frame
        v.field.tokensWidth = 40
        XCTAssertEqual(v.field.scroll?.frame.minX, scroll.minX + 40)
        XCTAssertEqual(v.field.placeholder.frame.minX, placeholder.minX + 40)
        v.field.hasTokens = true
        XCTAssertFalse(v.field.isEmpty)
        v.field.textDidEndEditing(Notification(name: NSText.didEndEditingNotification))
        XCTAssertEqual(v.state, .focus)
        v.field.hasTokens = false
        v.field.textDidEndEditing(Notification(name: NSText.didEndEditingNotification))
        XCTAssertEqual(v.state, .none)
        w.close()
    }

    func testHiddenClearAndCancelHandler() {
        let (w, v) = make()
        v.change(state: .focus, animated: false)
        XCTAssertFalse(v.field.clear.isHidden)
        v.field.isClearHidden = true
        XCTAssertTrue(v.field.clear.isHidden)
        v.field.isClearHidden = false
        XCTAssertFalse(v.field.clear.isHidden)
        var cancels = 0
        v.field.onCancel = { cancels += 1 }
        v.setString("x")
        let p = v.convert(NSPoint(x: v.field.clear.frame.midX, y: v.field.clear.frame.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown { v.mouseDown(with: event) } else { v.mouseUp(with: event) }
        }
        XCTAssertEqual(cancels, 1)
        XCTAssertEqual(v.query, "x")
        w.close()
    }

    func testAnimatedResizeSlidesTheBackgroundAndClear() throws {
        let (w, v) = make()
        v.change(state: .focus, animated: false)
        v.setSize(NSSize(width: 200, height: 30), animated: true)
        XCTAssertEqual(v.frame.size, NSSize(width: 200, height: 30))
        XCTAssertEqual(v.field.clear.frame.minX, 200 - 10 - 13)
        let bounds = try XCTUnwrap(v.field.layer.animation(forKey: "search.resize.bounds") as? CABasicAnimation)
        XCTAssertEqual((bounds.fromValue as? NSValue)?.rectValue.width, 300)
        XCTAssertEqual(bounds.duration, 0.2, accuracy: 0.0001)
        XCTAssertNotNil(v.field.clear.animation(forKey: "search.resize.position"))
        v.setSize(NSSize(width: 250, height: 30), animated: false)
        XCTAssertEqual(v.field.clear.frame.minX, 250 - 10 - 13)
        w.close()
    }

    func testTheClearButtonIsAnAccessibleButtonWhileShown() throws {
        let (w, v) = make()
        XCTAssertFalse((v.accessibilityChildren() ?? []).contains { $0 is LoomSearchClearElement })
        v.field.clearAccessibilityLabel = "Clear"
        v.change(state: .focus, animated: false)
        v.setString("hello")
        let clear = try XCTUnwrap((v.accessibilityChildren() ?? []).compactMap { $0 as? LoomSearchClearElement }.first)
        XCTAssertEqual(clear.accessibilityRole(), .button)
        XCTAssertEqual(clear.accessibilityLabel(), "Clear")
        XCTAssertEqual(clear.accessibilityFrame().size, v.field.clear.frame.size)
        var cancels = 0
        v.field.onCancel = { cancels += 1 }
        XCTAssertTrue(clear.accessibilityPerformPress())
        XCTAssertEqual(cancels, 1)
        v.field.onCancel = nil
        XCTAssertTrue(clear.accessibilityPerformPress())
        XCTAssertEqual(v.query, "")
        v.field.isClearHidden = true
        XCTAssertFalse((v.accessibilityChildren() ?? []).contains { $0 is LoomSearchClearElement })
        w.close()
    }

    func testTheInputLabelFollowsThePlaceholder() throws {
        let (w, v) = make()
        let input = try XCTUnwrap(v.field.input)
        XCTAssertEqual(input.accessibilityLabel(), "Search")
        var style = v.style
        style.placeholder = "Suche"
        v.style = style
        XCTAssertEqual(input.accessibilityLabel(), "Suche")
        XCTAssertEqual(input.accessibilityPlaceholderValue(), "Suche")
        XCTAssertEqual(v.accessibilityLabel(), "Suche")
        w.close()
    }

    func testWhileLoadingTheClearElementCoversTheSpinnerAndCancels() throws {
        let (w, v) = make()
        v.field.clearAccessibilityLabel = "Clear"
        v.change(state: .focus, animated: false)
        v.setString("hello")
        v.field.isLoading = true
        XCTAssertTrue(v.field.clear.isHidden)
        XCTAssertFalse(v.field.spinner.isHidden)
        let clear = try XCTUnwrap((v.accessibilityChildren() ?? []).compactMap { $0 as? LoomSearchClearElement }.first)
        XCTAssertEqual(clear.accessibilityLabel(), "Clear")
        XCTAssertEqual(clear.accessibilityFrame().size, v.field.spinner.frame.size)
        var cancels = 0
        v.field.onCancel = { cancels += 1 }
        XCTAssertTrue(clear.accessibilityPerformPress())
        XCTAssertEqual(cancels, 1)
        v.field.isLoading = false
        v.field.cancel(false)
        XCTAssertFalse((v.accessibilityChildren() ?? []).contains { $0 is LoomSearchClearElement })
        w.close()
    }

    func document(_ body: String, decls: String = "state q = \"\"") throws -> (NSWindow, LoomView) {
        let document = try Document(data: LoomCompiler.compile("""
        \(decls)
        \(body)
        """).encoded())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: 400, height: 100))
        window.contentView = view
        view.updateNow()
        return (window, view)
    }

    static let fieldPage = "ZStack(alignment: .topLeading) { SearchField(\"Search\", text: $q).id(\"q\").frame(width: 300, height: 30).margin(leading: 20, top: 30) }.frame(width: 400, height: 100)"

    func click(_ view: LoomView, _ window: NSWindow, at point: CGPoint) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                        context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
            if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
        }
    }

    func testADocumentSearchFieldDrawsItsChromeInTheElementLayerAndHostsOnlyTheTextView() throws {
        let (window, view) = try document(Self.fieldPage)
        defer { window.close() }
        let element = try XCTUnwrap(view.element(id: "q"))
        let field = try XCTUnwrap(view.searchField(for: element))
        XCTAssertTrue(field.layer.superlayer === element.renderObject as? CALayer)
        XCTAssertEqual(field.layer.frame, CGRect(x: 0, y: 0, width: 300, height: 30))
        XCTAssertEqual(field.frame, view.rect(of: element))
        let native = try XCTUnwrap(view.nativeView(for: element) as? NSClipView)
        XCTAssertTrue(native.documentView is LoomSearchInput)
        XCTAssertTrue(native.superview === view)
        XCTAssertTrue(native.isHidden)
        XCTAssertFalse(view.subviews.contains { $0 is LoomSearchView })
        field.change(state: .focus, animated: false)
        XCTAssertFalse(native.isHidden)
        XCTAssertEqual(native.frame, field.hostRect(field.inputFrame))
        XCTAssertEqual(native.frame.minX, 20 + 33)
    }

    func testPressingADocumentFieldFocusesItAndItsClearButtonEmptiesTheQuery() throws {
        let (window, view) = try document(Self.fieldPage)
        defer { window.close() }
        let element = try XCTUnwrap(view.element(id: "q"))
        let field = try XCTUnwrap(view.searchField(for: element))
        let frame = view.rect(of: element)
        try click(view, window, at: CGPoint(x: frame.minX + field.holder.frame.midX, y: frame.midY))
        XCTAssertEqual(field.state, .focus)
        XCTAssertTrue(window.firstResponder === field.input)
        field.setString("bridge")
        view.updateNow()
        XCTAssertEqual(view.runtime.value(of: "q"), .string("bridge"))
        let clear = field.hostRect(field.clear.frame)
        try click(view, window, at: CGPoint(x: clear.midX, y: clear.midY))
        XCTAssertEqual(field.query, "")
        XCTAssertEqual(field.state, .focus)
    }

    func testVoiceOverSeesAnIdleDocumentFieldAsASearchFieldAndTheTextViewOnceFocused() throws {
        let (window, view) = try document(Self.fieldPage)
        defer { window.close() }
        let element = try XCTUnwrap(view.element(id: "q"))
        let field = try XCTUnwrap(view.searchField(for: element))
        let idle = view.accessibilityChildren() ?? []
        let ax = try XCTUnwrap(idle.compactMap { $0 as? LoomSearchAccessibility }.first)
        XCTAssertEqual(ax.accessibilityRole(), .textField)
        XCTAssertEqual(ax.accessibilitySubrole(), .searchField)
        XCTAssertEqual(ax.accessibilityLabel(), "Search")
        XCTAssertTrue(ax.accessibilityParent() as AnyObject? === view)
        XCTAssertTrue(ax.accessibilityPerformPress())
        XCTAssertEqual(field.state, .focus)
        field.clearAccessibilityLabel = "Clear"
        field.setString("hello")
        let focused = view.accessibilityChildren() ?? []
        XCTAssertFalse(focused.contains { $0 is LoomSearchAccessibility })
        XCTAssertTrue(focused.contains { ($0 as AnyObject) === field.scroll })
        let clear = try XCTUnwrap(focused.compactMap { $0 as? LoomSearchClearElement }.first)
        XCTAssertEqual(clear.accessibilityFrame().size, field.clear.frame.size)
        XCTAssertTrue(clear.accessibilityPerformPress())
        XCTAssertEqual(field.query, "")
    }

    func testRemovingADocumentFieldDetachesItsLayerAndClosesTheEmptySearch() throws {
        let (window, view) = try document("ZStack { if show { SearchField(\"Search\", text: $q).id(\"q\").frame(width: 300, height: 30) } }.frame(width: 400, height: 100)",
                                          decls: "state q = \"\"\nstate show = true")
        defer { window.close() }
        let element = try XCTUnwrap(view.element(id: "q"))
        let field = try XCTUnwrap(view.searchField(for: element))
        let scroll = try XCTUnwrap(field.scroll)
        field.change(state: .focus, animated: false)
        XCTAssertTrue(window.firstResponder === field.input)
        view.runtime.set("show", .bool(false))
        view.updateNow()
        XCTAssertNil(field.layer.superlayer)
        XCTAssertNil(scroll.superview)
        XCTAssertNil(field.host)
        XCTAssertEqual(field.state, .none)
        XCTAssertFalse(window.firstResponder === field.input)
    }
}

