import Foundation
import PlatformLinux
import PlatformServices

public final class LinuxPlatform: PlatformServicing {
    private let base: PlatformServicing
    public let filePanels: PlatformFilePanels
    public let notifications: PlatformNotifications
    public var workspace: PlatformWorkspace { base.workspace }
    public var accessibility: PlatformAccessibility { base.accessibility }
    public var pasteboard: PlatformPasteboard { base.pasteboard }
    public var screens: PlatformScreens { base.screens }
    public var cursor: PlatformCursor { base.cursor }
    public var haptics: PlatformHaptics { base.haptics }
    public var sounds: PlatformSounds { base.sounds }
    public var sharing: PlatformSharing { base.sharing }
    public var application: PlatformApplication { base.application }
    public var input: PlatformInput { base.input }
    public var glass: PlatformGlassFactory { base.glass }

    init(portal: PortalBus?, notifications: DesktopNotificationBus?) {
        base = Platform.current
        filePanels = portal.map { PortalFilePanels(bus: $0) } ?? base.filePanels
        self.notifications = notifications.map { DesktopNotificationCenter(bus: $0) } ?? base.notifications
    }

    public func pasteboard(named name: String) -> PlatformPasteboard { base.pasteboard(named: name) }

    @discardableResult public static func install() -> Bool {
        let portal = HostPortalBus.connect()
        let notifications = HostNotificationBus.connect()
        guard portal != nil || notifications != nil else { return false }
        Platform.install(LinuxPlatform(portal: portal, notifications: notifications))
        return true
    }
}
