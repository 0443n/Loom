public struct TrimEndpoints: Equatable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    public var isFinite: Bool {
        start.isFinite && end.isFinite
    }
}

public struct TrimRetarget: Equatable, Sendable {
    public struct Outgoing {
        public let beginTime: Double
        public let duration: Double
        public let sampleStart: (Double) -> Double
        public let sampleEnd: (Double) -> Double

        public init(beginTime: Double, duration: Double, sampleStart: @escaping (Double) -> Double, sampleEnd: @escaping (Double) -> Double) {
            self.beginTime = beginTime
            self.duration = duration
            self.sampleStart = sampleStart
            self.sampleEnd = sampleEnd
        }

        public func presentationTime(at timestamp: Double) -> Double? {
            guard timestamp.isFinite, beginTime.isFinite, duration.isFinite, duration >= 0 else { return nil }
            return min(max(timestamp, beginTime), beginTime + duration)
        }
    }

    public struct Pair: Equatable, Sendable {
        public let generation: Int
        public let presentationTime: Double?
        public let from: TrimEndpoints
        public let model: TrimEndpoints
    }

    public private(set) var generation: Int
    public private(set) var model: TrimEndpoints

    public init?(model: TrimEndpoints) {
        guard model.isFinite else { return nil }
        self.generation = 0
        self.model = model
    }

    public mutating func retarget(to target: TrimEndpoints, at timestamp: Double, outgoing: Outgoing?) -> Pair? {
        guard target.isFinite, timestamp.isFinite else { return nil }
        var from = model
        var sampledAt: Double?
        if let outgoing {
            guard let time = outgoing.presentationTime(at: timestamp) else { return nil }
            let sampled = TrimEndpoints(start: outgoing.sampleStart(time), end: outgoing.sampleEnd(time))
            guard sampled.isFinite else { return nil }
            from = sampled
            sampledAt = time
        }
        guard generation < Int.max else { return nil }
        generation += 1
        model = target
        return Pair(generation: generation, presentationTime: sampledAt, from: from, model: target)
    }

    public mutating func recycle(to model: TrimEndpoints) -> Bool {
        guard model.isFinite, generation < Int.max else { return false }
        generation += 1
        self.model = model
        return true
    }

    public func isCurrent(_ pair: Pair) -> Bool {
        pair.generation == generation
    }
}
