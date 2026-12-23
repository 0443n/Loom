import Foundation

public enum LoomRevealEdge: String, Equatable {
    case top
    case bottom
}

public enum LoomRevealMode: Equatable {
    case centered(flash: Bool)
    case minimal(edge: LoomRevealEdge, previous: String?)
}

public final class LoomPendingReveal {
    public let id: String
    public let mode: LoomRevealMode
    public var waitingForLazyRows = false
    private var placementCompletion: (() -> Void)?

    public init(id: String, mode: LoomRevealMode, placementCompletion: (() -> Void)? = nil) {
        self.id = id
        self.mode = mode
        self.placementCompletion = placementCompletion
    }

    public func takePlacementCompletion() -> (() -> Void)? {
        defer { placementCompletion = nil }
        return placementCompletion
    }
}

public enum LoomMinimalRevealMath {
    public static func animationStart(
        presentedOffset: CGFloat?,
        target: CGFloat,
        viewportHeight: CGFloat,
        maxScrollOffset: CGFloat
    ) -> (offset: CGFloat, near: Bool)? {
        guard let presentedOffset else { return nil }
        if abs(presentedOffset - target) <= viewportHeight {
            return (presentedOffset, true)
        }
        let from = presentedOffset < target ? target - viewportHeight : target + viewportHeight
        return (min(max(0, from), maxScrollOffset), false)
    }

    public static func targetOffset(
        rowMinY: CGFloat,
        rowHeight: CGFloat,
        viewportMinY: CGFloat,
        viewportHeight: CGFloat,
        scrollOffsetY: CGFloat,
        contentSizeHeight: CGFloat,
        insetTop: CGFloat,
        insetBottom: CGFloat,
        maxScrollOffset: CGFloat,
        edge: LoomRevealEdge,
        previousHeight: CGFloat
    ) -> (offset: CGFloat, canAnimate: Bool) {
        let height = max(0, viewportHeight - insetBottom)
        let documentHeight = max(viewportHeight, contentSizeHeight - insetTop - insetBottom)
        let adjustedRowMinY = (rowMinY - viewportMinY + scrollOffsetY - insetTop).rounded()
        let relativeInset = edge == .top ? -previousHeight : previousHeight
        let edgeY = edge == .top ? adjustedRowMinY : adjustedRowMinY - (height - rowHeight)
        let roundedY = min(max(edgeY + relativeInset, -insetTop), documentHeight - height).rounded()
        let clippedY = min(roundedY, documentHeight - viewportHeight + insetBottom)
        let addition = edge == .top ? -insetTop : 0
        let offset = clippedY + addition + insetTop
        return (min(max(0, offset), maxScrollOffset), offset >= 0)
    }
}
