#if LOOM_PORTABLE
import Foundation
import Loom2D
import Loom3D
import LoomAudio
import LoomCore
import LoomUI

extension Screen: LoomAudioHost {
    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var sounds: LoomAudioAssetSource? { hostingView?.sounds ?? ownSounds }
    var spatialAudioSources: [LoomSpatialAudioSource] {
        let sources: [LoomSpatialAudioSource?] = [physicsSimulation, scenes?.first]
        return sources.compactMap { $0 }
    }
    var audioPlugin: LoomAudioPlugin? { sound }

    var loomIsVisible: Bool {
        guard let parent else { return RenderWindows.all.contains { $0.screen === self } }
        return parent.loomIsVisible && parent.nested.values.contains { $0 === self }
    }
}
#endif
