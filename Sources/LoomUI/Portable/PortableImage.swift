#if LOOM_PORTABLE
@_exported import class LoomCore.LoomIconCatalog
import Foundation
import LoomCore

public struct LoomImage: Hashable {
    private enum Content {
        case empty
        case pixels(LoomPixelImage)
        case vector(LoomVector, LoomVectorTable.Scaling)
    }

    private final class Picture {
        let content: Content
        let size: CGSize

        init(_ content: Content, size: CGSize) {
            self.content = content
            self.size = size
        }
    }

    private let picture: Picture

    private init(_ picture: Picture) { self.picture = picture }

    public init(_ image: LoomPixelImage, size: CGSize) { self.init(Picture(.pixels(image), size: size)) }
    public init(_ image: LoomPixelImage) { self.init(image, size: image.pixelSize) }
    public init(size: CGSize) { self.init(Picture(.empty, size: size)) }

    public init?(vector: LoomVector, scaling: LoomVectorTable.Scaling = .vector) {
        guard LoomIconImagePlan.acceptsVectorSize(vector.size) else { return nil }
        self.init(Picture(.vector(vector, scaling), size: vector.size))
    }

    public var size: CGSize { picture.size }
    public var identity: AnyObject { picture }
    public var cgImage: LoomPixelImage? { cgImage(scale: 1) }

    public var vector: LoomVector? {
        guard case let .vector(vector, _) = picture.content else { return nil }
        return vector
    }

    public func cgImage(scale: CGFloat, size: CGSize? = nil) -> LoomPixelImage? { image(scale: scale, size: size, tint: nil) }

    public func image(scale: CGFloat, size: CGSize? = nil, tint: LoomColor?) -> LoomPixelImage? {
        switch picture.content {
        case .empty: return nil
        case let .pixels(image): return image
        case let .vector(vector, _):
            return LoomPictureBackends.current?.image(of: LoomVectorPicture(vector: vector, size: size ?? picture.size, scale: scale, tint: tint))
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.picture === rhs.picture }
    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(picture)) }

    public struct Weak {
        private weak var picture: Picture?
        public init(_ image: LoomImage) { picture = image.picture }
        public var image: LoomImage? { picture.map { LoomImage($0) } }
    }
}

private struct VectorImageFactory: LoomIconImageFactory {
    func makeIconImage(_ vector: LoomVector) -> LoomImage? { LoomImage(vector: vector) }
}

public final class LoomIconSet: LoomIconCatalog {
    public struct FormatError: Error, CustomStringConvertible {
        public let description: String
    }

    private let images: LoomIconSetImages<VectorImageFactory>

    public override init(table: LoomVectorTable) {
        images = LoomIconSetImages(table: table, factory: VectorImageFactory())
        super.init(table: table)
    }

    public convenience init(bytes: [UInt8]) throws {
        self.init(table: try Self.read(bytes, limitError: FormatError.init))
    }

    public func image(named name: String) -> LoomImage? { images.image(named: name) }
    public var cachedImages: Int { images.cachedImages }
}
#endif
