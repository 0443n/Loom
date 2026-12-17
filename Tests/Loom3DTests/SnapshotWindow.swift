import AppKit

final class SnapshotWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }

    convenience init(hosting view: NSView) {
        self.init(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        contentView = view
    }
}
