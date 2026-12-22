import Foundation
import PlatformLinux
import PlatformServices

public final class LinuxPlatform: PlatformServicing {
    private let base: PlatformServicing
    public let filePanels: PlatformFilePanels
    public var workspace: PlatformWorkspace { base.workspace }
    public var accessibility: PlatformAccessibility { base.accessibility }
    public var pasteboard: PlatformPasteboard { base.pasteboard }
    public var screens: PlatformScreens { base.screens }
    public var cursor: PlatformCursor { base.cursor }
    public var haptics: PlatformHaptics { base.haptics }
    public var sounds: PlatformSounds { base.sounds }
    public var notifications: PlatformNotifications { base.notifications }
    public var sharing: PlatformSharing { base.sharing }
    public var application: PlatformApplication { base.application }
    public var input: PlatformInput { base.input }
    public var glass: PlatformGlassFactory { base.glass }

    init(_ bus: PortalBus) {
        base = Platform.current
        filePanels = PortalFilePanels(bus: bus)
    }

    public func pasteboard(named name: String) -> PlatformPasteboard { base.pasteboard(named: name) }

    @discardableResult public static func install() -> Bool {
        guard let bus = HostPortalBus.connect() else { return false }
        Platform.install(LinuxPlatform(bus))
        return true
    }
}
