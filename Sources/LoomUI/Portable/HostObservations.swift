import Foundation

final class LoomHostObservations {
    private var tokens: [Notification.Name: NSObjectProtocol] = [:]

    func watch(_ name: Notification.Name, of object: AnyObject?, _ action: @escaping () -> Void) {
        stop(name)
        #if canImport(ObjectiveC)
        tokens[name] = NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { _ in action() }
        #else
        // Foundation off Apple systems keeps the object of an observer alive
        let isAny = object == nil
        tokens[name] = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak object] note in
            if isAny || object.map({ $0 === note.object as AnyObject }) == true { action() }
        }
        #endif
    }

    func stop(_ name: Notification.Name) {
        if let token = tokens.removeValue(forKey: name) { NotificationCenter.default.removeObserver(token) }
    }

    func stopAll() {
        for token in tokens.values { NotificationCenter.default.removeObserver(token) }
        tokens = [:]
    }

    deinit { stopAll() }
}
