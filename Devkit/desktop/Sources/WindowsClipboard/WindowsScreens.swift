#if os(Windows) && LOOM_PLATFORM_SERVICES
import CLoomHost
import Foundation
import PlatformServices
import PlatformWindows

final class WindowsScreens: PlatformScreens {
    private static let lock = NSLock()
    private static var listed: [(monitor: WindowsMonitor, isActive: Bool)] = []

    private let base: PlatformScreens

    init(base: PlatformScreens) { self.base = base }

    var all: [PlatformScreen] { WindowsDisplayLayout(Self.monitors().map(\.monitor)).screens }

    var main: PlatformScreen? {
        let monitors = Self.monitors()
        let layout = WindowsDisplayLayout(monitors.map(\.monitor))
        return monitors.first(where: \.isActive).flatMap { layout.screen(for: $0.monitor.bounds) } ?? layout.screens.first
    }

    func observeParameters(_ handler: @escaping () -> Void) -> PlatformObservation { base.observeParameters(handler) }

    private static func monitors() -> [(monitor: WindowsMonitor, isActive: Bool)] {
        lock.withLock {
            listed = []
            loom_displays_list { path, display in
                let bounds = WindowsRect(left: Int(display.left), top: Int(display.top), right: Int(display.right), bottom: Int(display.bottom))
                let work = WindowsRect(left: Int(display.work_left), top: Int(display.work_top), right: Int(display.work_right), bottom: Int(display.work_bottom))
                WindowsScreens.listed.append((WindowsMonitor(devicePath: String(cString: path), bounds: bounds, workArea: work, dpi: Int(display.dpi),
                                                             refreshRate: Double(display.refresh), isPrimary: display.primary), display.active))
            }
            return listed
        }
    }
}
#endif
