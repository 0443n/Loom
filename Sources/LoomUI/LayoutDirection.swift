import AppKit
import LoomCore

extension LoomView {
    private static let liveViews = NSHashTable<LoomView>.weakObjects()
    private static var storedInterfaceRightToLeft = false

    public static var interfaceRightToLeft: Bool { storedInterfaceRightToLeft }

    public static func setInterfaceRightToLeft(_ on: Bool) {
        guard storedInterfaceRightToLeft != on else { return }
        storedInterfaceRightToLeft = on
        for view in liveViews.allObjects { view.applyLayoutDirection() }
    }

    func registerLayoutDirection() {
        LoomView.liveViews.add(self)
        let rtl = userInterfaceLayoutDirection == .rightToLeft
        guard rtl else { return }
        layoutEngine.rightToLeft = true
        syncEnvironmentDirection()
    }

    func syncEnvironmentDirection() {
        guard layoutEngine.rightToLeft || runtime.value(of: LoomView.environmentDirectionSlot) == .bool(true) else { return }
        runtime.set(LoomView.environmentDirectionSlot, .bool(layoutEngine.rightToLeft))
    }

    static let environmentDirectionSlot = "env.rtl"

    func applyLayoutDirection() {
        let rtl = userInterfaceLayoutDirection == .rightToLeft
        guard layoutEngine.rightToLeft != rtl else { return }
        layoutEngine.rightToLeft = rtl
        syncEnvironmentDirection()
        runtime.root.invalidateSubtreeLayout()
        renderer.detach(runtime.root)
        update(force: true)
    }
}
