import Foundation
import LoomCore

public extension LoomContextInk {
    convenience init(document: Document) { self.init(document: document, trust: .app) }

    func prepare(state: [String: Value], size: CGSize, theme: LoomTheme) { prepare(state: state, size: size, theme: theme, fonts: [:]) }

    func prepare(state: [String: Value], size: CGSize, theme: LoomTheme, images: [String: LoomPixelImage], labels: [String: LoomCoreTextBackend.Label] = [:]) {
        guard !images.isEmpty else { return prepare(state: state, size: size, theme: theme, fonts: [:], labels: labels) }
        var resolved = theme
        resolved.contextImages = images
        resolved.images = { images[$0] ?? theme.images?($0) }
        prepare(state: state, size: size, theme: resolved, fonts: [:], labels: labels)
    }

    typealias Geometry = LoomInkGeometry
    var size: CGSize { runtime.root.frame.size }
    func geometry(of id: String) -> Geometry? { Geometry(of: id, in: runtime.root) }

    internal func resolve(state: [String: Value], theme: LoomTheme, fonts: [String: LoomFont]) -> LoomTheme {
        for (name, value) in state { runtime.set(name, value) }
        _ = runtime.flush()
        var resolved = theme
        if !fonts.isEmpty { resolved.nativeFonts.merge(fonts) { _, override in override } }
        return resolved
    }

    internal static func renderPixels(in bounds: CGRect, scale: CGFloat, over previous: LoomPixelImage?) -> (width: Int, height: Int)? {
        guard scale > 0, LoomRuntimeLimits.isSane(bounds),
              let pixels = LoomRuntimeLimits.bitmap(width: bounds.width, height: bounds.height, scale: scale) else { return nil }
        if let previous, previous.width != pixels.width || previous.height != pixels.height { return nil }
        return pixels
    }
}
