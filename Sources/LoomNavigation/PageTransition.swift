import AppKit

public struct LoomPageMetrics: Equatable {
    public var keepLeft: CGFloat
    public var keepIn: Bool
    public var insetLeft: CGFloat
    public var fullSlide: Bool
    public var opaque: Bool

    public init(keepLeft: CGFloat = 0, keepIn: Bool = false, insetLeft: CGFloat = 0, fullSlide: Bool = false, opaque: Bool = true) {
        self.keepLeft = keepLeft
        self.keepIn = keepIn
        self.insetLeft = insetLeft
        self.fullSlide = fullSlide
        self.opaque = opaque
    }

    public func keptLeft(in width: CGFloat) -> CGFloat {
        width == keepLeft ? 0 : keepLeft
    }
}

public struct LoomPageMotion {
    public var duration: CFTimeInterval
    public var timing: CAMediaTimingFunction?

    public init(duration: CFTimeInterval, timing: CAMediaTimingFunction?) {
        self.duration = duration
        self.timing = timing
    }
}

public struct LoomStageGeometry: Equatable {
    public var width: CGFloat
    public var exitX: CGFloat
    public var slotLeading: CGFloat
    public var slotTrailing: CGFloat

    public init(width: CGFloat, exitX: CGFloat? = nil, slotLeading: CGFloat = 0, slotTrailing: CGFloat = 0) {
        self.width = width
        self.exitX = exitX ?? width
        self.slotLeading = slotLeading
        self.slotTrailing = slotTrailing
    }

    public var slotWidth: CGFloat { width - slotLeading - slotTrailing }

    public func scaled(_ base: CFTimeInterval) -> CFTimeInterval {
        base * (1 + max(0, slotLeading) / max(1, width))
    }

    public func motion(base: CFTimeInterval) -> LoomPageMotion {
        if let section = LoomNavigationStage.sectionMotion {
            return LoomPageMotion(duration: section.duration, timing: section.timing)
        }
        return LoomPageMotion(duration: scaled(base), timing: nil)
    }
}

public struct LoomTransitionPlan: Equatable {
    public var incomingFrom: CGFloat
    public var incomingTo: CGFloat
    public var outgoingFrom: CGFloat
    public var outgoingTo: CGFloat

    public init(incomingFrom: CGFloat, incomingTo: CGFloat, outgoingFrom: CGFloat, outgoingTo: CGFloat) {
        self.incomingFrom = incomingFrom
        self.incomingTo = incomingTo
        self.outgoingFrom = outgoingFrom
        self.outgoingTo = outgoingTo
    }

    public init(isPush: Bool, geometry: LoomStageGeometry, incoming: LoomPageMetrics, outgoing: LoomPageMetrics, outgoingX: CGFloat, interactiveX: CGFloat?) {
        let width = geometry.width
        let keepLeft = incoming.keptLeft(in: width)
        let outgoingKeepsLeft = outgoing.keepLeft > 0 && outgoing.keepLeft != width
        outgoingFrom = outgoingX
        if isPush {
            incomingFrom = interactiveX ?? width
            incomingTo = keepLeft + incoming.insetLeft
            if outgoingKeepsLeft {
                outgoingTo = geometry.exitX
            } else if keepLeft > 0 {
                outgoingTo = 0
            } else {
                outgoingTo = LoomNavigationStage.retreat(width: geometry.slotWidth, fullSlide: incoming.fullSlide)
            }
        } else {
            if let interactiveX {
                incomingFrom = interactiveX
            } else if outgoingKeepsLeft {
                incomingFrom = 0
            } else {
                incomingFrom = LoomNavigationStage.retreat(width: geometry.slotWidth, fullSlide: outgoing.fullSlide)
            }
            incomingTo = incoming.insetLeft
            outgoingTo = width
        }
    }
}

public struct LoomPage {
    public let view: NSView
    public let backdrop: NSView
    public let opaque: Bool

    public init(view: NSView, backdrop: NSView, opaque: Bool) {
        self.view = view
        self.backdrop = backdrop
        self.opaque = opaque
    }
}

final class LoomPageUnderlay: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
}

extension LoomNavigationStage {
    public func logicalX(of page: NSView) -> CGFloat {
        Self.pageX(page.frame.minX, width: page.frame.width, in: frame.width)
    }

    func place(_ page: NSView, at x: CGFloat) {
        page.setFrameOrigin(NSPoint(x: Self.pageX(x, width: page.frame.width, in: frame.width), y: page.frame.minY))
    }

    func slide(_ page: NSView, to x: CGFloat, duration: CFTimeInterval, animated: Bool = true, curve: CAMediaTimingFunctionName? = nil, timing: CAMediaTimingFunction? = nil, completion: ((Bool) -> Void)? = nil) {
        Self.move(page, to: Self.pageX(x, width: page.frame.width, in: frame.width), duration: duration, animated: animated, curve: curve, timing: timing, completion: completion)
    }

    func underlay(in page: NSView) -> NSView {
        let underlay = LoomPageUnderlay(frame: frame)
        page.addSubview(underlay, positioned: .below, relativeTo: page.subviews.first)
        underlay.setFrameOrigin(NSMakePoint(underlay.frame.minX, -page.frame.minY))
        return underlay
    }

    public func transition(isPush: Bool, incoming: LoomPage, outgoing: LoomPage, plan: LoomTransitionPlan, motion: LoomPageMotion, interactive: Bool, commit: () -> Void, updateHeaders: () -> Void, outgoingFinished: @escaping (Bool) -> Void, incomingFinished: @escaping (Bool) -> Void) {
        if !interactive {
            incoming.backdrop.layer?.opacity = isPush ? 0 : 1
            outgoing.backdrop.layer?.opacity = 1
        }
        commit()

        let incomingUnderlay = incoming.opaque ? nil : underlay(in: incoming.view)
        let outgoingUnderlay = outgoing.opaque ? nil : underlay(in: outgoing.view)

        let parkBeforeAttach = isPush && incoming.view.superview == nil
        if parkBeforeAttach {
            place(incoming.view, at: plan.incomingFrom)
        }
        let reveal = prepareTransition(to: incoming.view, from: outgoing.view, isPush: isPush, updateHeaders: updateHeaders)

        CATransaction.begin()
        defer {
            reveal()
            CATransaction.commit()
        }
        place(outgoing.view, at: plan.outgoingFrom)
        if !parkBeforeAttach {
            place(incoming.view, at: plan.incomingFrom)
        }

        if isPush {
            Self.fade(incoming.backdrop, to: 1, duration: motion.duration / 3, animated: true, curve: nil, timing: motion.timing)
        }
        slide(outgoing.view, to: plan.outgoingTo, duration: motion.duration, timing: motion.timing, completion: { [weak outgoingUnderlay] finished in
            outgoingUnderlay?.removeFromSuperview()
            outgoingFinished(finished)
        })
        slide(incoming.view, to: plan.incomingTo, duration: motion.duration, timing: motion.timing, completion: { [weak incomingUnderlay] finished in
            incomingUnderlay?.removeFromSuperview()
            incomingFinished(finished)
        })
        if !isPush {
            Self.fade(outgoing.backdrop, to: 0, duration: motion.duration / 3, animated: true, curve: nil, timing: motion.timing)
        }
    }
}

public final class LoomSwipeBack {
    private final class Underlay {
        weak var view: NSView?

        init(_ view: NSView) {
            self.view = view
        }
    }

    private var underlays: [Underlay] = []

    public init() {}

    public func removeUnderlays() {
        let views = underlays
        underlays.removeAll()
        for underlay in views {
            underlay.view?.removeFromSuperview()
        }
    }

    public func begin(on stage: LoomNavigationStage, active: LoomPage, previous: LoomPage) {
        stage.addSubview(previous.view, positioned: .below, relativeTo: active.view)
        removeUnderlays()
        if !previous.opaque {
            underlays.append(Underlay(stage.underlay(in: previous.view)))
        }
        if !active.opaque {
            underlays.append(Underlay(stage.underlay(in: active.view)))
        }
    }

    public func update(on stage: LoomNavigationStage, delta: CGFloat, geometry: LoomStageGeometry, active: NSView, activeMetrics: LoomPageMetrics, previous: NSView, previousMetrics: LoomPageMetrics) -> CGFloat {
        let keepLeft = activeMetrics.keptLeft(in: geometry.width)
        let activeRestX = keepLeft + activeMetrics.insetLeft
        let previousStart = keepLeft > 0 ? 0 : LoomNavigationStage.retreat(width: geometry.slotWidth, fullSlide: activeMetrics.fullSlide)
        let swipe = LoomNavigationStage.swipePosition(delta: delta, width: geometry.width, activeX: activeRestX, previousX: previousStart, fullSlide: activeMetrics.fullSlide)
        stage.place(active, at: swipe.position)
        stage.place(previous, at: swipe.previous + previousMetrics.insetLeft)
        active.layer?.opacity = swipe.opacity
        return swipe.position - activeRestX
    }

    public func cancel(on stage: LoomNavigationStage, geometry: LoomStageGeometry, active: NSView, activeMetrics: LoomPageMetrics, previous: NSView, previousMetrics: LoomPageMetrics, duration: CFTimeInterval, curve: CAMediaTimingFunctionName?, animated: Bool, previousStillHidden: @escaping () -> Bool) {
        let keepLeft = activeMetrics.keptLeft(in: geometry.width)
        let duration = geometry.scaled(duration)
        stage.slide(active, to: keepLeft + activeMetrics.insetLeft, duration: duration, animated: animated, curve: curve)

        let previousStart: CGFloat
        if keepLeft > 0 {
            previousStart = 0
        } else if activeMetrics.fullSlide {
            previousStart = -geometry.slotWidth
        } else {
            previousStart = -round(geometry.slotWidth / 3.0)
        }

        LoomNavigationStage.fade(active, to: 1, duration: duration / 2, animated: animated, curve: .easeOut)
        stage.slide(previous, to: previousStart + previousMetrics.insetLeft, duration: duration, animated: animated, curve: curve, completion: { [weak self, weak previous] completed in
            if completed {
                self?.removeUnderlays()
            }
            if completed, keepLeft == 0, previousStillHidden() {
                previous?.removeFromSuperview()
            }
        })
    }
}
