import AppKit

extension LoomView {
    func observeVisibleRect() {
        let center = NotificationCenter.default
        for observer in visibleRectObservers { center.removeObserver(observer) }
        visibleRectObservers = []
        guard onVisibleRectChange != nil, window != nil else {
            reportedVisibleRect = nil
            return
        }
        let report: (Notification) -> Void = { [weak self] _ in self?.reportVisibleRect() }
        visibleRectObservers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: self, queue: nil, using: report))
        var ancestor = superview
        while let view = ancestor {
            if let clip = view as? NSClipView {
                clip.postsBoundsChangedNotifications = true
                visibleRectObservers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: nil, using: report))
                visibleRectObservers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: nil, using: report))
            }
            ancestor = view.superview
        }
        reportVisibleRect()
    }

    func reportVisibleRect() {
        guard let callback = onVisibleRectChange, window != nil else { return }
        let rect = visibleRect
        guard rect != reportedVisibleRect else { return }
        reportedVisibleRect = rect
        callback(rect)
    }
}
