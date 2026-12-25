import Foundation
import LoomCore
import LoomGeometry

struct LoomInteractionHold: Equatable {
    private(set) var isHeld = false

    mutating func change(isHidden: Bool, opacity: Float?, isAttached: Bool) -> Bool? {
        let held = LoomInteractionRules.isHeld(isHidden: isHidden, opacity: opacity)
        guard held != isHeld, isAttached else { return nil }
        isHeld = held
        return held
    }
}

struct LoomInteractionCanvas: Equatable {
    let width: Int
    let height: Int
    let scale: CGFloat
    let region: CGRect
    let transform: CGAffineTransform

    init?(_ frame: CGRect, scale: CGFloat) {
        guard let pixels = LoomInteractionRules.pixels(frame.size, scale: scale) else { return nil }
        (width, height, self.scale) = (pixels.width, pixels.height, scale)
        let size = CGSize(width: Self.side(width, scale), height: Self.side(height, scale))
        region = CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
        transform = CGAffineTransform(scaleX: scale, y: scale)
            .translatedBy(x: 0, y: frame.height)
            .scaledBy(x: 1, y: -1)
            .translatedBy(x: -frame.minX, y: -frame.minY)
    }

    private static func side(_ pixels: Int, _ scale: CGFloat) -> CGFloat {
        let side = CGFloat(pixels) / scale
        return side * scale < CGFloat(pixels) ? side.nextUp : side
    }
}

enum LoomInteractionPicture<Image> {
    case supplied(Image?)
    case contents(Image)
    case drawn

    init(supplied: Image??, hasChildren: @autoclosure () -> Bool, contents: @autoclosure () -> Image?) {
        if let supplied {
            self = .supplied(supplied)
        } else if !hasChildren(), let contents = contents() {
            self = .contents(contents)
        } else {
            self = .drawn
        }
    }

    func image(draw: () -> Image?) -> Image? {
        switch self {
        case let .supplied(image): return image
        case let .contents(image): return image
        case .drawn: return draw()
        }
    }
}

extension LoomInteractionRules {
    static func whileShown<Result>(_ isHidden: Bool, _ hide: (Bool) -> Void, _ draw: () -> Result) -> Result {
        guard isHidden else { return draw() }
        hide(false)
        defer { hide(true) }
        return draw()
    }
}
