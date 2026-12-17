import AppKit
import LoomCore

extension LoomView {
    func activePointerTarget(_ handles: (Element) -> Bool) -> Element? {
        var dragged: Element?
        if var drag = dragGesture { dragged = currentDragElement(&drag) }
        for candidate in [dragged, currentPressElement()] {
            if let e = candidate, !e.style.disabled, handles(e) { return e }
        }
        return nil
    }

    func updatePinchRouting() {
        let needed = runtime.pinchHandlers && window != nil
            && (activePointerTarget { $0.style.onMagnify != nil || $0.style.onRotate != nil } != nil || magnifyTarget != nil || rotateTarget != nil)
        if needed, pinchRoutingMonitor == nil {
            pinchRoutingMonitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .rotate]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                return self.routePinch(event) ? nil : event
            }
        } else if !needed, let monitor = pinchRoutingMonitor {
            NSEvent.removeMonitor(monitor)
            pinchRoutingMonitor = nil
        }
    }

    func endPinchRouting() {
        dragGesture = nil
        updatePinchRouting()
    }

    func routePinch(_ event: NSEvent) -> Bool {
        let p = convert(event.locationInWindow, from: nil)
        let handled: Bool
        if event.type == .magnify {
            handled = gestureMagnify(at: p, phase: event.phase, magnification: event.magnification)
        } else {
            handled = gestureRotate(at: p, phase: event.phase, degrees: CGFloat(event.rotation))
        }
        updatePinchRouting()
        return handled
    }
}
