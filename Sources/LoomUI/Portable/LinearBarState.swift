import Foundation
import LoomCore

struct LoomLinearPaint: Equatable {
    let tint: ColorRef?
    let background: ColorRef?
    let fetching: Value
    let preview: Value
}

struct LoomLinearPicture {
    private var name = ""
    private(set) var isShown = false

    mutating func forget() { name = "" }

    mutating func needsUpdate(to next: String, scale: CGFloat, shownScale: CGFloat) -> Bool {
        guard next != name || (isShown && shownScale != scale) else { return false }
        name = next
        return true
    }

    mutating func load<Image>(_ images: ((String) -> Image?)?) -> Image? {
        let image = name.isEmpty ? nil : images?(name)
        isShown = image != nil
        return image
    }
}
