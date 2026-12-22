import AppKit
import LoomCore

public enum LoomAssets {
    public static func data(_ name: String) -> Data? { NSDataAsset(name: name)?.data }
}

public struct LoomImage: Hashable {
    private let native: NSImage

    public init(_ image: CGImage) { self.init(image, size: image.systemSize) }
    public init(_ image: CGImage, size: CGSize) { native = NSImage(cgImage: image, size: size) }
    public init(size: CGSize) { native = NSImage(size: size) }

    public init?(data: Data) {
        guard let image = NSImage(data: data) else { return nil }
        native = image
    }

    public init?(named name: String, in bundle: Bundle? = nil) {
        guard let image = bundle.map({ $0.image(forResource: name) }) ?? NSImage(named: name) else { return nil }
        native = image
    }

    @available(macOS 11.0, *)
    public init?(symbol name: String, size: CGFloat, weight: LoomFontWeight) {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight.native)) else { return nil }
        native = image
    }

    public init?(vector: LoomVector, scaling: LoomVectorTable.Scaling = .vector, raster: LoomIconRaster = .shared) {
        guard let image = LoomIconImage.make(vector, scaling: scaling, raster: raster) else { return nil }
        native = image
    }

    public var size: CGSize { native.size }
    public var cgImage: CGImage? { native.cgImage(forProposedRect: nil, context: nil, hints: nil) }
    public func cgImage(scale: CGFloat, size: CGSize? = nil) -> CGImage? {
        var rect = CGRect(origin: .zero, size: size ?? native.size)
        return native.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: AffineTransform(scale: scale)])
    }

    public var identity: AnyObject { native }
    public var pattern: CGColor { NSColor(patternImage: native).cgColor }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.native === rhs.native }
    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(native)) }

    public func precomposed(_ color: CGColor? = nil, flipVertical: Bool = false, flipHorizontal: Bool = false, scale: CGFloat = System.backingScale, zoom: CGFloat = 1) -> CGImage {
        native.precomposed(color, flipVertical: flipVertical, flipHorizontal: flipHorizontal, scale: scale, zoom: zoom)
    }
}

public extension LoomImage {
    struct Weak {
        private weak var native: NSImage?
        public init(_ image: LoomImage) { native = image.native }
        public var image: LoomImage? { native.map { LoomImage($0) } }
    }

    init(_ image: NSImage) { native = image }
    var nsImage: NSImage { native }
}
