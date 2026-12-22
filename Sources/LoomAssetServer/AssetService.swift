import Foundation
@_exported import LoomAssetCore
import LoomAssetWire
import LoomServiceSandbox

public final class LoomAssetService: NSObject, NSXPCListenerDelegate, LoomAssetServiceProtocol {
    private let lock = NSLock()
    private var connections: [ObjectIdentifier: NSXPCConnection] = [:]
    private let processor = LoomAssetProcessor { exit(EXIT_FAILURE) }
    private static let sandboxed = LoomServiceSandbox.isActive

    public static func run() -> Never {
        let service = LoomAssetService()
        let listener = NSXPCListener.service()
        listener.delegate = service
        listener.resume()
        exit(EXIT_FAILURE)
    }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let id = ObjectIdentifier(connection)
        lock.lock()
        guard Self.sandboxed, connections.count < LoomAssetServiceInterface.maxRequests else {
            lock.unlock()
            return false
        }
        connections[id] = connection
        lock.unlock()
        connection.invalidationHandler = { [weak self] in self?.removeConnection(id) }
        connection.interruptionHandler = { [weak connection] in connection?.invalidate() }
        connection.exportedInterface = LoomAssetServiceInterface.make()
        connection.exportedObject = self
        connection.resume()
        return true
    }

    private func removeConnection(_ id: ObjectIdentifier) {
        lock.lock()
        connections.removeValue(forKey: id)
        lock.unlock()
    }

    public func prepare(_ input: Data, operation: Int32, reply: @escaping (Int32, Data?, NSDictionary?) -> Void) {
        guard Self.sandboxed, NSXPCConnection.current() != nil else {
            reply(LoomAssetServiceInterface.Status.unavailable.rawValue, nil, nil)
            return
        }
        processor.prepare(input, operation: operation) { status, output in
            switch output {
            case let .files(files)?: reply(status.rawValue, nil, files as NSDictionary)
            case let .value(payload)?: reply(status.rawValue, payload, nil)
            case nil: reply(status.rawValue, nil, nil)
            }
        }
    }
}
