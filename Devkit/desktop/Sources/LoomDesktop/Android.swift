#if os(Android)
import Foundation
import CLoomHost

private var screen: Screen?

@_cdecl("loom_android_start")
public func start() -> Bool {
    do {
        screen = try Screen(Options(["fixtures/settings.root.loom"]))
        screen?.emitted = { name, _ in
            loom_android_log(name)
            return true
        }
        return true
    } catch {
        loom_android_log(String(describing: error))
        return false
    }
}

@_cdecl("loom_android_frame")
public func frame(_ width: Float, _ height: Float, _ scale: Float, _ time: Double) {
    screen?.frame(CGSize(width: Double(width), height: Double(height)), scale: Double(scale), time: time)
}

@_cdecl("loom_android_tap")
public func tap(_ x: Float, _ y: Float) {
    let point = CGPoint(x: Double(x), y: Double(y))
    screen?.down(point, button: 0, clicks: 1, modifiers: 0)
    screen?.up(point, button: 0, clicks: 1, modifiers: 0)
    screen?.exit()
}

@_cdecl("loom_android_scroll")
public func scroll(_ x: Float, _ y: Float, _ dy: Float) {
    screen?.scroll(CGPoint(x: Double(x), y: Double(y)), dx: 0, dy: Double(dy), precise: true)
    screen?.exit()
}

@_cdecl("loom_android_back")
public func back(_ release: Bool) -> Bool {
    guard let screen, screen.editing else { return false }
    if release { screen.key("escape", modifiers: 0) }
    return true
}

@_cdecl("loom_android_stop")
public func stop() {
    screen = nil
}
#endif
