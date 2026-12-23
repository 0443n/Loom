import LoomCore

public protocol LoomNativeAnimatedControl: LoomNativeControl {
    func apply(_ values: [String: Double])
    func handle(event name: String, arguments: [Value])
}

public extension LoomNativeAnimatedControl {
    func handle(event name: String, arguments: [Value]) {}
}
