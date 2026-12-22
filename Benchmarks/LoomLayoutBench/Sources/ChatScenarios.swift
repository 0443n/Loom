import CoreGraphics
import Foundation
import LoomCore

private let middle = CGPoint(x: 480, y: 680)

private func react(_ stage: Stage, slot: String = "messages", rows: Range<Int>) {
    let index = stage.data.random.int(rows)
    guard index >= 0, index < stage.count(slot) else { return }
    let reactions = (0..<stage.data.random.int(1..<6)).map { stage.data.reaction($0) }
    stage.apply(slot, [.patch(key: .int(index + 1), fields: ["reactions": .list(reactions)], at: index)], animation: 0.25)
}

extension Scenario {
    static let chats: [Scenario] = [
        Scenario("chat-fling-live", "10,000 mixed-media messages flung both ways while messages arrive and reactions animate", seed: 1,
                 state: { ["messages": .list($0.messages(10_000))] },
                 step: { stage, frame in
                     stage.fling(frame, pattern: [1, 1, -1, 1], at: middle)
                     if frame % 12 == 6 {
                         let count = stage.count("messages")
                         let message = stage.data.message(count + 1)
                         stage.apply("messages", [.insert(at: count, record: message)], animation: 0.25)
                     }
                     if frame % 3 == 0 { react(stage, rows: 9900..<10_000) }
                 }),
        Scenario("chat-stream-burst", "A 1,500-word streamed answer grows every other frame at the bottom while a burst of messages lands", seed: 2,
                 state: { ["messages": .list($0.messages(3000)), "answer": .list([])] },
                 step: { stage, frame in
                     if frame % 2 == 0 {
                         var random = SeededData(seed: 900 + UInt64(frame / 240))
                         guard case let .list(spans) = random.spans(180) else { return }
                         let shown = 480 + frame / 2 % 120
                         var answer = Array(spans.prefix(shown / 4 + 1))
                         answer.append(.record(["text": .string(random.sentence(1..<(2 + shown % 9)))]))
                         stage.set("answer", .list(answer))
                     }
                     if frame % 15 == 7 {
                         let count = stage.count("messages")
                         let message = stage.data.message(count + 1)
                         stage.apply("messages", [.insert(at: count, record: message)], animation: 0.25)
                     }
                 }),
        Scenario("chat-history-prepend", "Scrolling up through history while 100-message pages land above the viewport", seed: 3,
                 state: { ["messages": .list($0.messages(4000, from: 100_000))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 40, pattern: [1], at: middle)
                     if frame % 40 == 20 {
                         let first = 100_000 - 100 * (frame / 40 + 1)
                         let page = stage.data.messages(100, from: first)
                         stage.apply("messages", page.enumerated().map { .insert(at: $0.offset, record: $0.element) })
                         stage.set("loading", .bool(frame % 80 == 20))
                     }
                 }),
        Scenario("chat-selection", "Selection mode slides every visible bubble while rows are swept into the selection", seed: 4,
                 state: { ["messages": .list($0.messages(800))] },
                 step: { stage, frame in
                     let cycle = frame % 120
                     if cycle == 4 { stage.set("selecting", .bool(true), animation: 0.3) }
                     if cycle > 20, cycle < 96, cycle % 3 == 0 {
                         stage.set("picked", .list((0..<(cycle / 3 - 5)).map { .int(800 - $0) }), animation: 0.15)
                     }
                     if cycle == 100 { stage.set("picked", .list([]), animation: 0.3); stage.set("selecting", .bool(false), animation: 0.3) }
                     if cycle > 40, cycle < 90 { stage.fling(cycle - 41, every: 60, speed: 60, pattern: [1], at: middle) }
                 }),
        Scenario("chat-glass-chrome", "A fling under four blurred bars with a playing waveform in the pinned bar", seed: 5,
                 state: { ["messages": .list($0.messages(5000))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 50, pattern: [1, -1, 1], at: middle)
                     if frame % 2 == 0 { stage.set("listening", .double(Double(frame % 200) / 200)) }
                     if frame % 10 == 0 { react(stage, rows: 4900..<5000) }
                 }),
        Scenario("chat-context-menu", "The reaction menu springs open and shut over a chat that scales and blurs behind it", seed: 6,
                 state: { ["messages": .list($0.messages(5000))] },
                 step: { stage, frame in
                     if frame % 48 == 5 { stage.set("open", .int(5000 - frame / 48), animation: 0.35) }
                     if frame % 48 == 32 { stage.set("open", .int(0), animation: 0.25) }
                     if frame % 6 == 0 { react(stage, rows: 4985..<5000) }
                 }),
        Scenario("chat-rich-text", "Long formatted posts with code, quotes, links and mixed scripts flung cold", seed: 7,
                 state: { data in ["messages": .list((1...500).map { data.article($0) })] },
                 step: { stage, frame in stage.fling(frame, every: 45, speed: 170, pattern: [-1, -1, -1, 1], at: middle) }),
        Scenario("chat-albums-loading", "Albums and photos flung while forty downloads report progress", seed: 8,
                 state: { ["messages": .list($0.messages(900, kinds: ["album", "album", "photo", "text"]))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 55, pattern: [1, 1, -1], at: middle)
                     if frame % 3 == 0 {
                         let progress = Double(frame % 120) / 119
                         stage.apply("messages", (0..<40).map { .patch(key: .int(900 - $0), fields: ["progress": .double(progress)], at: 899 - $0) })
                     }
                 }),
        Scenario("voice-playback", "Eight speaking avatars and six playing voice messages tick over a moving history", seed: 9,
                 state: { ["messages": .list($0.messages(500, kinds: ["voice", "voice", "text", "file"])), "speakers": .list($0.speakers(8))] },
                 step: { stage, frame in
                     let speakers = (0..<8).map { index -> Value in
                         .record(["id": .int(index), "name": .string(SeededData.names[index]), "hue": .int(index * 45), "level": .double(abs(sin(Double(frame + index * 9) / 11)))])
                     }
                     if frame % 4 == 0 { stage.set("speakers", .list(speakers)) }
                     let progress = Double(frame) / 240
                     stage.apply("messages", (0..<6).map { .patch(key: .int(500 - $0 * 2), fields: ["progress": .double(progress.truncatingRemainder(dividingBy: 1)), "playing": .bool(true)], at: 499 - $0 * 2) })
                     if frame % 90 < 40 { stage.fling(frame % 90, every: 90, speed: 60, pattern: [1], at: middle) }
                 }),
    ]
}
