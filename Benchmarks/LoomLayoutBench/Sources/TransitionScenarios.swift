import CoreGraphics
import Foundation
import LoomCore

private let wide = CGSize(width: 1500, height: 1360)

extension Scenario {
    static let transitions: [Scenario] = [
        Scenario("modal-over-list", "A sheet with its own list springs over the scaled chat list, scrolls, gathers people and closes", size: CGSize(width: 520, height: 1360), seed: 61,
                 state: { ["chats": .list($0.chats(500)), "people": .list($0.chats(700))] },
                 step: { stage, frame in
                     let cycle = frame % 120
                     if cycle == 3 { stage.set("open", .bool(true), animation: 0.4) }
                     if cycle > 24, cycle < 84 { stage.fling(cycle - 25, every: 60, speed: 120, pattern: [-1], at: CGPoint(x: 260, y: 600)) }
                     if cycle > 30, cycle < 90, cycle % 6 == 0 {
                         var people = SeededData(seed: 61)
                         stage.set("chosen", .list(people.chats((cycle - 24) / 6)), animation: 0.2)
                     }
                     if cycle == 94 { stage.set("open", .bool(false), animation: 0.35); stage.set("chosen", .list([])) }
                 }),
        Scenario("theme-switch", "Light and dark swap five times a second across a chat list and an open chat in motion", size: wide, seed: 62,
                 state: { ["chats": .list($0.chats(400)), "messages": .list($0.messages(500))] },
                 step: { stage, frame in
                     if frame % 24 == 6 { stage.switchTheme(dark: frame / 24 % 2 == 0) }
                     stage.fling(frame, every: 60, speed: 80, pattern: [1, -1], at: CGPoint(x: 700, y: 400))
                 }),
        Scenario("window-resize", "A live window resize sweeps through three breakpoints and reflows bubbles, wraps and grids", size: wide, seed: 63,
                 state: { ["chats": .list($0.chats(300)), "messages": .list($0.messages(500)), "photos": .list($0.tiles(300))] },
                 step: { stage, frame in
                     if frame == 0 { stage.view.viewWillStartLiveResize() }
                     let phase = Double(frame) / 120 * 2 * .pi
                     stage.resize(to: CGSize(width: (1240 + 520 * cos(phase)).rounded(), height: (1200 + 140 * sin(phase * 1.5)).rounded()))
                 }),
        Scenario("sidebar-drag-reflow", "Dragging the divider rewraps every visible bubble and chat row on each pointer move", size: wide, seed: 64,
                 state: { ["chats": .list($0.chats(400)), "messages": .list($0.messages(700, kinds: ["text", "text", "text", "link", "photo"]))] },
                 step: { stage, frame in
                     let point = CGPoint(x: 323 + 150 * sin(Double(frame) / 60 * .pi), y: 400)
                     if frame == 0 { stage.press(at: CGPoint(x: 323, y: 400)) } else { stage.drag(to: point) }
                 }),
        Scenario("everything-window", "A full 5K window: chat list, live chat under glass, playing stickers, call blobs, info panel and toasts all move at once", size: CGSize(width: 2400, height: 1360), seed: 65,
                 state: { ["chats": .list($0.chats(500)), "messages": .list($0.messages(5000)), "photos": .list($0.tiles(600)), "speakers": .list($0.speakers(5)), "stickers": .list($0.emojiItems(400, section: 0, animated: 1))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 40, pattern: [1, -1, 1, 1, -1, -1], at: CGPoint(x: [900, 160, 1000, 900, 160, 1000][frame / 40 % 6], y: 700))
                     if frame % 60 == 10 { stage.set("open", .bool(frame % 120 == 10), animation: 0.4) }
                     if frame % 60 == 20 { stage.set("toast", .string(frame % 120 == 20 ? "Link copied" : ""), animation: 0.3) }
                     if frame % 4 == 0 {
                         stage.set("speakers", .list((0..<5).map { .record(["id": .int($0), "name": .string(SeededData.names[$0]), "hue": .int($0 * 60), "level": .double(abs(sin(Double(frame + $0 * 7) / 10)))]) }))
                     }
                     if frame % 3 == 0 {
                         stage.apply("chats", (0..<6).map { _ in
                             let index = stage.data.random.int(0..<40)
                             return .patch(key: .int(index), fields: ["unread": .int(frame + 1), "typing": .string(stage.data.random.chance(0.5) ? "Ines" : "")], at: index)
                         }, animation: 0.2)
                         let row = stage.data.random.int(4960..<5000)
                         stage.apply("messages", [.patch(key: .int(row + 1), fields: ["reactions": .list((0..<stage.data.random.int(1..<6)).map { stage.data.reaction($0) })], at: row)], animation: 0.25)
                     }
                     if frame % 12 == 9 {
                         let count = stage.count("messages")
                         let message = stage.data.message(count + 1)
                         stage.apply("messages", [.insert(at: count, record: message)], animation: 0.25)
                     }
                 }),
    ]
}
