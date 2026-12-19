import AppKit
import LoomCore

extension LoomView: LoomThemeReader {
    public var loomThemeKey: Value { .int(theme.identity) }

    public var loomBackingScale: Value { .double(Double(renderer.scale)) }

    public func loomColorComponents(_ color: Value) -> Value {
        if case let .list(items) = color {
            guard items.count <= 64 else { return .null }
            return .list(items.map(components))
        }
        return components(color)
    }

    private func components(_ color: Value) -> Value {
        guard let ref = ColorRef(color), let resolved = theme.colorOrNil(ref),
              let srgb = NSColor(cgColor: resolved)?.usingColorSpace(.sRGB) else { return .null }
        return .list([.double(Double(srgb.redComponent)), .double(Double(srgb.greenComponent)), .double(Double(srgb.blueComponent)), .double(Double(srgb.alphaComponent))])
    }

    public func loomObserveTheme(_ changed: @escaping () -> Void) -> () -> Void {
        let id = nextThemeListener
        nextThemeListener += 1
        themeListeners[id] = changed
        return { [weak self] in self?.themeListeners[id] = nil }
    }

    func notifyThemeListeners() {
        for id in themeListeners.keys.sorted() { themeListeners[id]?() }
    }
}
