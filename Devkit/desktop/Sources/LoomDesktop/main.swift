import CLoomHost
import Foundation
import LoomCore

enum Desktop {
    static var screen: Screen?
    static var steps: [Options.Step] = []
    static var ahead = 0.0
    static var home: Screen?

    static func start() throws -> Screen {
        var folder = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        while let base = folder {
            let page = base.appendingPathComponent("demo/home.loom")
            if FileManager.default.fileExists(atPath: page.path) { return try start(page, base) }
            folder = base.path == "/" || base.pathComponents.count < 2 ? nil : base.deletingLastPathComponent()
        }
        throw Failure(Options.usage)
    }

    private static func start(_ page: URL, _ base: URL) throws -> Screen {
        var screens: [(title: String, file: URL)] = [("Welcome", base.appendingPathComponent("demo/welcome.loom"))]
        if FileManager.default.fileExists(atPath: base.appendingPathComponent("assets/prelude/prelude.loom").path) {
            let known = try Options.defaults(base.appendingPathComponent("fixtures/desktop.json"))
            screens = known.map { ($0.value.title ?? $0.key, base.appendingPathComponent("fixtures/\($0.key).loom")) }.sorted { $0.title < $1.title } + screens
        }
        let list = Value.list(screens.enumerated().map { .record(["id": .int($0.offset), "title": .string($0.element.title), "detail": .string($0.element.file.lastPathComponent)]) })
        let made = try Screen(Options([page.path]), state: ["screens": list])
        made.emitted = { name, args in
            guard name == "open", let index = args.first?.asInt, screens.indices.contains(index) else { return false }
            do {
                screen = try Screen(Options([screens[index].file.path]))
            } catch {
                Log.warn("\(error)")
                home?.show(["problem": .string("\(error)")])
            }
            loom_host_redraw()
            return true
        }
        home = made
        return made
    }

    static func back() -> Bool {
        guard let home, screen !== home else { return false }
        screen = home
        loom_host_redraw()
        return true
    }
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
    let arguments = Array(CommandLine.arguments.dropFirst())
    let options = arguments.isEmpty ? nil : try Options(arguments)
    Log.verbose = options?.verbose ?? false
    let screen = try options.map { try Screen($0) } ?? Desktop.start()
    Desktop.screen = screen
    Desktop.steps = options?.steps ?? []
    let width = Float(screen.initialSize.width), height = Float(screen.initialSize.height)
    let finished: Bool
    if let options, let shot = options.shot {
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
                let name = Screen.keys[Int(code)]
                if name == "escape", Desktop.screen?.editing != true, Desktop.back() { return }
                Desktop.screen?.key(name, modifiers: modifiers)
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
