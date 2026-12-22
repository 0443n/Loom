import CoreGraphics
import LoomCore

private let gallery = CGSize(width: 1800, height: 1360)
private let middle = CGPoint(x: 900, y: 680)

extension Scenario {
    static let media: [Scenario] = [
        Scenario("media-grid-fling", "20,000 photos in dated sections flung while tiles are picked under a blurred bar", size: gallery, seed: 51,
                 state: { ["items": .list($0.tiles(20_000, section: 90))] },
                 step: { stage, frame in
                     stage.fling(frame, every: 45, speed: 190, pattern: [-1, -1, -1, 1], at: middle)
                     if frame % 6 == 0 { stage.set("picked", .list((0..<(frame / 6 % 30)).map { .int($0 * 3 + 1) }), animation: 0.15) }
                 }),
        Scenario("media-grid-zoom", "The photo grid zooms between six and fourteen columns with every tile in flight", size: gallery, seed: 52,
                 state: { ["items": .list($0.tiles(2000))] },
                 step: { stage, frame in
                     if frame % 24 == 2 { stage.set("columns", .int([10, 14, 10, 6, 8, 12, 8, 6][frame / 24 % 8]), animation: 0.3) }
                     if frame % 120 > 60 { stage.fling(frame % 120 - 61, every: 60, speed: 90, pattern: [-1], at: middle) }
                 }),
        Scenario("media-viewer-morph", "Photos morph out of the grid into a viewer over a blurring grid and step through a filmstrip", size: gallery, seed: 53,
                 state: { ["items": .list($0.tiles(1200))] },
                 step: { stage, frame in
                     let cycle = frame % 80
                     if cycle == 4 { stage.set("viewing", .int(frame / 80 * 3 + 6), animation: 0.35) }
                     if cycle > 24, cycle < 54, cycle % 6 == 0 { stage.set("viewing", .int(frame / 80 * 3 + 6 + cycle / 6), animation: 0.2) }
                     if cycle == 56 { stage.set("viewing", .int(0), animation: 0.35) }
                 }),
        Scenario("profile-parallax", "A profile header with a star field, blurred buttons and a photo grid collapses on every scroll step", size: CGSize(width: 460, height: 1360), seed: 54,
                 state: { ["items": .list($0.tiles(900))] },
                 step: { stage, frame in
                     let direction = frame / 50 % 2 == 0 ? -1.0 : 1
                     if frame % 50 <= 40 { stage.wheel(frame % 50 == 40 ? 0 : direction * 14, phase: frame % 50 == 0 ? 1 : frame % 50 == 40 ? 4 : 2, at: CGPoint(x: 230, y: 700)) }
                 }),
        Scenario("stories-collapse", "The story strip with loading rings folds into the title as the chat list scrolls", size: CGSize(width: 460, height: 1360), seed: 55,
                 state: { ["stories": .list($0.stories(24)), "chats": .list($0.chats(500))] },
                 step: { stage, frame in
                     let direction = frame / 40 % 2 == 0 ? -1.0 : 1
                     if frame % 40 <= 30 { stage.wheel(frame % 40 == 30 ? 0 : direction * 9, phase: frame % 40 == 0 ? 1 : frame % 40 == 30 ? 4 : 2, at: CGPoint(x: 230, y: 600)) }
                     if frame % 4 == 0 { stage.apply("stories", [.patch(key: .int(frame / 4 % 24), fields: ["loading": .bool(frame % 8 == 0)], at: frame / 4 % 24)]) }
                 }),
    ]
}
