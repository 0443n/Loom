import Foundation
import LoomCore

public struct LoomVectorPicture {
    public let vector: LoomVector
    public let size: CGSize
    public let scale: CGFloat
    public let tint: LoomColor?

    public init(vector: LoomVector, size: CGSize, scale: CGFloat, tint: LoomColor? = nil) {
        self.vector = vector
        self.size = size
        self.scale = scale
        self.tint = tint
    }
}

public struct LoomInkScene {
    public let root: Element
    public let frame: CGRect
    public let theme: LoomTheme
    public let labels: [String: LoomCoreTextBackend.Label]
}

public protocol LoomPictureBackend: AnyObject {
    func image(of picture: LoomVectorPicture) -> LoomPixelImage?
    func image(from data: Data, size: CGSize?, scale: CGFloat) -> LoomPixelImage?
    func image(named name: String) -> LoomPixelImage?
    func image(of scene: LoomInkScene, width: Int, height: Int, space: LoomColorSpace?, over previous: LoomPixelImage?) -> LoomPixelImage?
    func draw(_ scene: LoomInkScene, in context: LoomDrawingContext, dirtyRect: CGRect) -> Bool
}

public extension LoomPictureBackend {
    func image(from data: Data, size: CGSize?, scale: CGFloat) -> LoomPixelImage? { nil }
    func image(named name: String) -> LoomPixelImage? { nil }
    func image(of scene: LoomInkScene, width: Int, height: Int, space: LoomColorSpace?, over previous: LoomPixelImage?) -> LoomPixelImage? { nil }
    func draw(_ scene: LoomInkScene, in context: LoomDrawingContext, dirtyRect: CGRect) -> Bool { false }
}

public enum LoomPictureBackends {
    private static let lock = NSLock()
    private static var installed: LoomPictureBackend?

    public static var current: LoomPictureBackend? {
        get { lock.withLock { installed } }
        set { lock.withLock { installed = newValue } }
    }
}
