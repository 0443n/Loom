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

public protocol LoomPictureBackend: AnyObject {
    func image(of picture: LoomVectorPicture) -> LoomPixelImage?
}

public enum LoomPictureBackends {
    private static let lock = NSLock()
    private static var installed: LoomPictureBackend?

    public static var current: LoomPictureBackend? {
        get { lock.withLock { installed } }
        set { lock.withLock { installed = newValue } }
    }
}
