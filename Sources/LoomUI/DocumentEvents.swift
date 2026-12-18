import AppKit
import LoomCore

extension LoomView {
    static let liveScrollHandler = "liveScroll"
    static let windowInputHandler = "windowInput"

    func reportLiveScroll(_ e: Element, started: Bool) {
        guard e.kind == .scroll, runtime.hasHandler(Self.liveScrollHandler) else { return }
        let offset = documentScrollOffset(e)
        if started {
            documentLiveScroll = e
            documentLiveScrollOffset = offset
        } else {
            guard documentLiveScroll === e else { return }
            documentLiveScroll = nil
        }
        _ = handle(Self.liveScrollHandler, [.string(started ? "began" : "ended"), .double(Double(offset)), scrollIdentifier(e), .double(CACurrentMediaTime())])
    }

    func reportLiveScrollStep(_ e: Element) {
        let offset = documentScrollOffset(e)
        guard offset != documentLiveScrollOffset else { return }
        documentLiveScrollOffset = offset
        _ = handle(Self.liveScrollHandler, [.string("changed"), .double(Double(offset)), scrollIdentifier(e), .double(CACurrentMediaTime())])
    }

    private func scrollIdentifier(_ e: Element) -> Value {
        e.style.id.isEmpty ? .null : .string(e.style.id)
    }

    private func documentScrollOffset(_ e: Element) -> CGFloat {
        e.scrollOffset.y - e.contentInsetTop
    }

    func updateWindowInputMonitor() {
        let needed = window != nil && runtime.hasHandler(Self.windowInputHandler)
        if needed, windowInputMonitor == nil {
            windowInputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                self.reportWindowInput(event, in: window)
                return event
            }
        } else if !needed, let monitor = windowInputMonitor {
            NSEvent.removeMonitor(monitor)
            windowInputMonitor = nil
        }
    }

    func reportWindowInput(_ event: NSEvent, in window: NSWindow) {
        let kind: String
        switch event.type {
        case .scrollWheel: kind = "scroll"
        case .leftMouseDown: kind = event.modifierFlags.contains(.control) ? "menu" : "press"
        default: kind = "menu"
        }
        let scroll = event.type == .scrollWheel
        let phase = !scroll ? "" : event.phase.contains(.began) ? "began" : event.phase.contains(.ended) ? "ended"
            : event.phase.contains(.cancelled) ? "cancelled" : event.phase.isEmpty ? "" : "changed"
        _ = handle(Self.windowInputHandler, [
            .string(kind), .double(scroll ? Double(event.scrollingDeltaX) : 0), .double(scroll ? Double(event.scrollingDeltaY) : 0),
            .string(phase), .bool(scroll && event.hasPreciseScrollingDeltas), .bool(windowInputIsOver(event, in: window)),
            .bool(scroll && !event.momentumPhase.isEmpty),
        ])
    }

    private func windowInputIsOver(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard bounds.contains(convert(event.locationInWindow, from: nil)), let content = window.contentView,
              let hit = content.hitTest(content.convert(event.locationInWindow, from: nil)) else { return false }
        return hit.isDescendant(of: self)
    }
}
