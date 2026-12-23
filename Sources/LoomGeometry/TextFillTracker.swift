public struct LoomTextFillTracker: Sendable {
    public static let trackedLimit = 128
    private var painted: [LoomRect]?

    public init(onEmptyCanvas: Bool = false) {
        painted = onEmptyCanvas ? [] : nil
    }

    public var isTracking: Bool { painted != nil }

    public mutating func takeEmpty(_ rect: LoomRect) -> Bool {
        guard let known = painted, known.count < Self.trackedLimit else {
            painted = nil
            return false
        }
        painted?.append(rect)
        return !known.contains { Self.intersects($0, rect) }
    }

    public mutating func note(_ rect: LoomRect) {
        _ = takeEmpty(rect)
    }

    public static func intersects(_ a: LoomRect, _ b: LoomRect) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a.maxX > b.minX && b.maxX > a.minX && a.maxY > b.minY && b.maxY > a.minY
    }
}
