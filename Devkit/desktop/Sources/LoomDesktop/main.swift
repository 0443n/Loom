import CLoomHost
import Foundation

enum Desktop {
    static var screen: Screen?
    static var steps: [Options.Step] = []
    static var ahead = 0.0
}

func frame(_ width: Float, _ height: Float, _ scale: Float, _ time: Double) {
    Desktop.screen?.frame(CGSize(width: Double(width), height: Double(height)), scale: Double(scale), time: time + Desktop.ahead)
}

func mouse(_ kind: UInt32, _ x: Float, _ y: Float, _ button: UInt32, _ clicks: UInt32, _ modifiers: UInt32) {
    guard let screen = Desktop.screen else { return }
    let p = CGPoint(x: Double(x), y: Double(y))
    switch kind {
    case 0: screen.move(p, held: button == 1)
    case 1: screen.down(p, button: button, clicks: Int(clicks), modifiers: modifiers)
    case 2: screen.up(p, button: button, clicks: Int(clicks), modifiers: modifiers)
    default: screen.exit()
    }
}

func perform(_ step: Options.Step) {
    guard let screen = Desktop.screen else { return }
    switch step {
    case let .click(x, y):
        screen.move(CGPoint(x: x, y: y), held: false)
        screen.down(CGPoint(x: x, y: y), button: 0, clicks: 1, modifiers: 0)
        screen.up(CGPoint(x: x, y: y), button: 0, clicks: 1, modifiers: 0)
    case let .menu(x, y):
        screen.down(CGPoint(x: x, y: y), button: 1, clicks: 1, modifiers: 0)
        screen.up(CGPoint(x: x, y: y), button: 1, clicks: 1, modifiers: 0)
    case let .hover(x, y): screen.move(CGPoint(x: x, y: y), held: false)
    case let .scroll(x, y, dx, dy): screen.scroll(CGPoint(x: x, y: y), dx: dx, dy: dy, precise: true)
    case let .type(text): screen.type(text)
    case let .key(name): screen.key(name, modifiers: 0)
    case let .wait(seconds): Desktop.ahead += seconds
    }
}

do {
    let options = try Options(Array(CommandLine.arguments.dropFirst()))
    Log.verbose = options.verbose
    let screen = try Screen(options)
    Desktop.screen = screen
    Desktop.steps = options.steps
    let width = Float(screen.initialSize.width), height = Float(screen.initialSize.height)
    let finished: Bool
    if let shot = options.shot {
        #if LOOM_CAPTURE
        finished = loom_host_capture(shot, width, height, Float(options.scale), { frame($0, $1, $2, $3) }, { index in
            guard Int(index) < Desktop.steps.count else { return false }
            perform(Desktop.steps[Int(index)])
            return true
        })
        #else
        throw Failure("this build cannot capture \(shot)")
        #endif
    } else {
        finished = loom_host_run(screen.title, width, height, { frame($0, $1, $2, $3) }, { mouse($0, $1, $2, $3, $4, $5) }, { x, y, dx, dy, precise in
            Desktop.screen?.scroll(CGPoint(x: Double(x), y: Double(y)), dx: Double(dx), dy: Double(dy), precise: precise)
        }, { kind, code, modifiers in
            if kind == 0, Int(code) < Screen.keys.count {
                Desktop.screen?.key(Screen.keys[Int(code)], modifiers: modifiers)
            } else if kind == 1, let scalar = Unicode.Scalar(code) {
                Desktop.screen?.type(String(Character(scalar)))
            }
        })
    }
    exit(finished ? 0 : 1)
} catch {
    Log.warn("\(error)")
    exit(1)
}
