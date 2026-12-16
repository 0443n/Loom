import AppKit

public protocol LoomHorizontalScrollConsumer: AnyObject {
    func consumesHorizontalScroll(atWindowPoint windowPoint: NSPoint) -> Bool
}
