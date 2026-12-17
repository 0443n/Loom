import AppKit
import LoomCore

public struct LoomMediaPayload: Equatable {
    public let kind: String
    public let data: Data
    public let revision: Int
}

public enum LoomMediaData {
    public static let didChange = Notification.Name("LoomMediaDataDidChange")
    public static let changedIDKey = "id"
    public static let dataMarker = "data"

    private static var payloads: [String: LoomMediaPayload] = [:]
    private static var revision = 0

    @discardableResult
    public static func register(_ data: Data, kind: String = "lottie", id: String) -> String {
        revision += 1
        payloads[id] = LoomMediaPayload(kind: kind, data: data, revision: revision)
        NotificationCenter.default.post(name: didChange, object: nil, userInfo: [changedIDKey: id])
        return source(kind: kind, id: id)
    }

    public static func remove(id: String) {
        guard payloads.removeValue(forKey: id) != nil else { return }
        NotificationCenter.default.post(name: didChange, object: nil, userInfo: [changedIDKey: id])
    }

    public static func payload(id: String) -> LoomMediaPayload? {
        payloads[id]
    }

    public static func source(kind: String = "lottie", id: String) -> String {
        "\(kind):\(dataMarker):\(id)"
    }
}

public struct LoomMediaSource: Equatable {
    public let kind: String
    public let name: String
    public let isData: Bool
    public let flags: [String]
    public let loop: Bool
    public let once: Bool
    public let still: Bool
    public let playing: Bool
    public let autoplay: Bool
    public let from: Int?
    public let to: Int?
    public let replay: String?

    public init?(_ source: String) {
        var parts = source.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty else { return nil }
        kind = parts.removeFirst()
        isData = parts.count >= 2 && parts[0] == LoomMediaData.dataMarker
        if isData { parts.removeFirst() }
        name = parts.removeFirst()
        guard !name.isEmpty else { return nil }
        flags = parts
        var options: [String: String] = [:]
        for flag in parts {
            guard let equals = flag.firstIndex(of: "=") else { continue }
            options[String(flag[..<equals])] = String(flag[flag.index(after: equals)...])
        }
        loop = parts.contains("loop")
        once = parts.contains("once")
        still = parts.contains("still")
        playing = !parts.contains("paused")
        autoplay = !parts.contains("manual")
        from = options["from"].flatMap { Int($0) }.map { max(0, $0) }
        to = options["to"].flatMap { Int($0) }.map { max(0, $0) }
        replay = options["play"]
    }

    public var dataID: String? { isData ? name : nil }

    public var payload: LoomMediaPayload? {
        guard let id = dataID, let payload = LoomMediaData.payload(id: id), payload.kind == kind else { return nil }
        return payload
    }

    public func frameRange(count: Int) -> ClosedRange<Int>? {
        guard count > 0 else { return nil }
        let last = count - 1
        let start = min(from ?? 0, last)
        let end = min(to ?? last, last)
        return start <= end ? start...end : end...start
    }
}

public enum LoomMediaPlaybackEvent {
    public static func ended(frame: Int) -> Value {
        .record(["event": .string("end"), "frame": .int(frame)])
    }

    public static func looped(frame: Int) -> Value {
        .record(["event": .string("loop"), "frame": .int(frame)])
    }
}

public protocol LoomMediaPlaybackControl: LoomNativeControl {
    var onPlaybackEvent: ((Value) -> Void)? { get set }
}
