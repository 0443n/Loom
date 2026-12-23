import Foundation
import LoomModelPayload

enum GLTFTextureDecoder {
    static func rgba(_ data: Data, maxDimension: Int, maxSourcePixels: Int) -> ModelPreviewPayload.Texture? {
        let bytes = [UInt8](data)
        let source = GLTFPNG.rgba(bytes, maxSourcePixels: maxSourcePixels) ?? GLTFJPEG.rgba(bytes, maxSourcePixels: maxSourcePixels)
            ?? GLTFWebP.rgba(bytes, maxSourcePixels: maxSourcePixels)
        guard let image = source?.fitted(maxDimension) else { return nil }
        return ModelPreviewPayload.Texture(width: image.width, height: image.height, pixels: Data(image.pixels))
    }
}
