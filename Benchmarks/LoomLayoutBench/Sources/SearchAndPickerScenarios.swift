import CoreGraphics
import LoomCore

private let column = CGSize(width: 520, height: 1360)
private let middle = CGPoint(x: 230, y: 540)

extension Scenario {
    static let searches: [Scenario] = [
        Scenario("search-typing", "Each keystroke filters 600 chats and 1,600 messages and rebuilds highlights and the people strip", size: column, seed: 31,
                 state: { ["chats": .list($0.chats(600)), "messages": .list($0.messages(1600, kinds: ["text"]))] },
                 step: { stage, frame in
                     let typed = ["s", "st", "sta", "stat", "station", "stati", "st", "", "m", "me", "meet", "meeting", "mee", "", "п", "при", "привет", ""]
                     if frame % 10 == 0 { stage.set("query", .string(typed[frame / 10 % typed.count])) }
                     if frame % 60 > 40 { stage.fling(frame % 60 - 41, every: 60, speed: 120, pattern: [-1], at: middle) }
                 }),
        Scenario("search-results-fling", "Mixed link, file and media results flung under sticky sections while result pages append", size: column, seed: 32,
                 state: { ["results": .list($0.results(1000))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 48, speed: 160, pattern: [-1, -1, 1], at: middle)
                     if frame % 30 == 15 {
                         let count = stage.count("results")
                         let page = stage.data.results(count + 40).suffix(40)
                         stage.apply("results", page.enumerated().map { .insert(at: count + $0.offset, record: $0.element) })
                         stage.set("status", .string("\(count + 40) results"))
                     }
                 }),
    ]

    static let pickers: [Scenario] = [
        Scenario("emoji-picker-fling", "4,500 emoji in sticky sections flung with animated emoji, a category strip and bounces", size: column, seed: 41,
                 state: { ["items": .list($0.emojiItems(4500, section: 110, animated: 0.35))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 48, speed: 160, pattern: [-1, -1, 1], at: middle)
                     if frame % 8 == 0 { stage.set("recent", .int(frame / 8 % 28)) }
                     if frame % 6 == 0 { stage.apply("items", (0..<4).map { .patch(key: .int(frame + $0 + 1), fields: ["bounce": .int(frame + 1)], at: frame + $0 + 1) }) }
                 }),
        Scenario("sticker-grid-fling", "1,500 stickers playing at 60 fps in a sectioned grid under repeated flings", size: column, seed: 42,
                 state: { ["items": .list($0.emojiItems(1500, section: 26, animated: 1))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 48, speed: 160, pattern: [-1, -1, 1], at: middle)
                     if frame % 16 == 0 { stage.set("pressed", .int(frame / 16 % 24 + 1)) }
                 }),
        Scenario("emoji-search-morph", "Typing filters 1,800 emoji and every surviving cell slides to its new slot", size: column, seed: 43,
                 state: { ["items": .list($0.emojiItems(1800, section: 0, animated: 0))] },
                 step: { stage, frame in
                     let typed = ["t", "th", "the", "", "s", "st", "sta", "", "w", "we", "", "co", "cof", ""]
                     if frame % 18 == 0 { stage.set("query", .string(typed[frame / 18 % typed.count]), animation: 0.25) }
                 }),
    ]
}
