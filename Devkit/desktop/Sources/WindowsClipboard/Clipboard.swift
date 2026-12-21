import Foundation

enum Format: UInt32, CaseIterable {
    case text, url, files, png

    var limit: Int {
        switch self {
        case .text, .files: return 4 << 20
        case .url: return 128 << 10
        case .png: return 16 << 20
        }
    }
}

protocol ClipboardOwner: AnyObject {
    var sequence: UInt32 { get }
    func open() -> Bool
    func close()
    func empty() -> Bool
    func size(_ format: Format) -> Int
    func read(_ format: Format, count: Int) -> [UInt8]?
    func publish(_ format: Format, bytes: [UInt8]) -> Bool
}

final class Clipboard {
    private let lock = NSLock()
    private let owner: ClipboardOwner
    private let cancelled: () -> Bool

    init(_ owner: ClipboardOwner, cancelled: @escaping () -> Bool = { Task.isCancelled }) {
        self.owner = owner
        self.cancelled = cancelled
    }

    var changeCount: Int { Int(owner.sequence) }

    private func access<T>(_ body: () -> T?) -> T? {
        lock.lock()
        defer { lock.unlock() }
        for attempt in 0..<5 {
            guard !cancelled() else { return nil }
            if owner.open() {
                defer { owner.close() }
                guard !cancelled() else { return nil }
                return body()
            }
            if attempt < 4 { Thread.sleep(forTimeInterval: 0.002) }
        }
        return nil
    }

    func snapshot<T>(_ body: ((Format) -> [UInt8]?) -> T?) -> T? {
        access {
            let sequence = owner.sequence
            let result = body { format in
                let count = owner.size(format)
                guard count > 0, count <= format.limit, !cancelled(),
                      let bytes = owner.read(format, count: count), bytes.count == count else { return nil }
                return bytes
            }
            return sequence == owner.sequence && !cancelled() ? result : nil
        }
    }

    func read(_ format: Format) -> [UInt8]? { snapshot { $0(format) } }

    func replace(_ offers: [Format: [UInt8]]) -> Bool {
        guard offers.allSatisfy({ !$1.isEmpty && $1.count <= $0.limit }) else { return false }
        return access {
            guard owner.empty() else { return false }
            for kind in Format.allCases {
                guard let bytes = offers[kind] else { continue }
                guard !cancelled(), owner.publish(kind, bytes: bytes) else {
                    _ = owner.empty()
                    return false
                }
            }
            return true
        } ?? false
    }
}
