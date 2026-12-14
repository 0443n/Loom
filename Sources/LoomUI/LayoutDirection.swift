import AppKit
import LoomCore
import LoomNavigation

extension LoomView {
    private static let liveViews = NSHashTable<LoomView>.weakObjects()
    static let liveSplitViews = NSHashTable<LoomSplitView>.weakObjects()
    static let liveSectionViews = NSHashTable<LoomSectionView>.weakObjects()

    public static var interfaceRightToLeft: Bool { LoomNavigationStage.rightToLeft }

    public static func setInterfaceRightToLeft(_ on: Bool) {
        guard LoomNavigationStage.rightToLeft != on else { return }
        LoomNavigationStage.rightToLeft = on
        for view in liveViews.allObjects { view.applyLayoutDirection() }
        for split in liveSplitViews.allObjects { split.needsLayout = true }
        for section in liveSectionViews.allObjects { section.needsLayout = true }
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
