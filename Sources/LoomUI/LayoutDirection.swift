import Foundation
import LoomCore
import LoomNavigation

extension LoomView {
    private static var liveViews = LoomWeakSet<LoomView>()
    static var liveSplits = LoomWeakSet<LoomSplit>()
    static var liveSections = LoomWeakSet<LoomSections>()

    public static var interfaceRightToLeft: Bool { LoomNavigationStage.rightToLeft }

    public static func setInterfaceRightToLeft(_ on: Bool) {
        guard LoomNavigationStage.rightToLeft != on else { return }
        LoomNavigationStage.rightToLeft = on
        for view in liveViews.live { view.applyLayoutDirection() }
        for split in liveSplits.live { split.needsLayout = true }
        for section in liveSections.live { section.view.markNeedsLayout() }
    }

    func registerLayoutDirection() {
        LoomView.liveViews.insert(self)
        guard isRightToLeftLayout else { return }
        layoutEngine.rightToLeft = true
        syncEnvironmentDirection()
    }

    func syncEnvironmentDirection() {
        guard layoutEngine.rightToLeft || runtime.value(of: LoomView.environmentDirectionSlot) == .bool(true) else { return }
        runtime.set(LoomView.environmentDirectionSlot, .bool(layoutEngine.rightToLeft))
    }

    static let environmentDirectionSlot = "env.rtl"

    func applyLayoutDirection() {
        let rtl = isRightToLeftLayout
        guard layoutEngine.rightToLeft != rtl else { return }
        layoutEngine.rightToLeft = rtl
        syncEnvironmentDirection()
        runtime.root.invalidateSubtreeLayout()
        renderer.detach(runtime.root)
        update(force: true)
    }
}
