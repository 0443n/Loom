import Foundation
import LoomCompiler
import LoomCore
#if !os(Android)
import LoomUI
#endif

extension Screen {
    struct Probe {
        var libraries: (LoomLibraries) -> LoomLibraries = { $0 }
        var prepare: (LoomRuntime) -> Void = { _ in }
        var diagnostics: LoomDiagnostics?
        var profiler: LoomProfiler?
        var keepsSizeSlots = false
        var moves = false
    }

    struct Parts {
        let document: Document
        let title: String
        let size: CGSize
        let theme: Palette
        let images: Images
        let environment: Environment
        let libraries: LoomLibraries
        let clock: Clock
        var trust = LoomTrust.app
        var state: [String: Value] = [:]
        var updates: [String: Value] = [:]
        var rightToLeft = false
        var background: String?
        var chosenTheme: (() throws -> Palette)?
        var nativeControls: Set<NodeKind> = []
        var isFixture = false
        var probe: Probe?
        #if !os(Android)
        var models: LoomModelAssetSource?
        var sounds: LoomAudioAssetSource?
        #endif
        var origin: AnyObject?

        init(document: Document, title: String, size: CGSize, theme: Palette, images: Images, environment: Environment, libraries: LoomLibraries, clock: Clock) {
            (self.document, self.title, self.size, self.theme) = (document, title, size, theme)
            (self.images, self.environment, self.libraries, self.clock) = (images, environment, libraries, clock)
        }
    }
}
