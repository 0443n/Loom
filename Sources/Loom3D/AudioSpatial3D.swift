import LoomCore
import LoomUI

extension LoomScenePlugin: SceneSpatialSource3D {
    var spatialContainer: Element? { container }
    var isScenePaused: Bool { config.paused }

    public func spatialListener() -> LoomAudioListener? {
        LoomAudioListener(eye: eye, target: lookTarget)
    }
}
