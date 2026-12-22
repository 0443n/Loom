import Foundation
import LoomCore

public struct SeededData {
    var random: SeededRandom

    public init(seed: UInt64) { random = SeededRandom(seed) }

    static let names = ["Marta Kowalska", "Deniz", "Olga Petrova", "Liam", "Noor Haddad", "Jonas Weber", "Aiko", "Sofia Marin", "Tariq", "Elena V.", "Pavel", "Chloé Dubois", "Ravi Patel", "Hanna", "Luca Bianchi", "Yusuf", "Ines", "Mateo Cruz", "Zoë", "Anders"]
    static let words = ["the", "meeting", "moved", "to", "Thursday", "so", "please", "check", "your", "calendar", "and", "bring", "photos", "from", "last", "weekend", "because", "everyone", "asked", "about", "that", "bridge", "near", "station", "where", "we", "found", "great", "coffee", "привет", "завтра", "в", "девять", "makemake", "extraordinarily", "long", "words", "wrap", "nicely", "عندما", "نلتقي", "🎉", "👍🏽", "日本語", "テスト", "ok", "yes", "maybe", "later", "tonight"]
    static let emoji = ["😀", "😂", "🥰", "😎", "🤔", "😭", "🔥", "❤️", "👍", "🎉", "🐻", "🦊", "🍕", "🍓", "⚽️", "🚗", "✈️", "🌈", "💡", "🎸", "👩‍💻", "🏳️‍🌈", "🇧🇷", "👨‍👩‍👧", "🧑🏽‍🚀", "🐙", "🌵", "🍩", "🏆", "🎧"]
    static let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Yesterday", "Today"]

    mutating func sentence(_ range: Range<Int>) -> String {
        (0..<random.int(range)).map { _ in random.pick(Self.words) }.joined(separator: " ")
    }

    mutating func time() -> Value { .string(String(format: "%02d:%02d", random.int(0..<24), random.int(0..<60))) }

    mutating func reaction(_ id: Int) -> Value {
        .record(["id": .int(id), "emoji": .string(Self.emoji[id % 12]), "count": .int(random.int(1..<240)), "mine": .bool(random.chance(0.2))])
    }

    mutating func message(_ id: Int, kind forced: String? = nil, day: Int? = nil) -> Value {
        let roll = random.unit()
        let kind = forced ?? (roll < 0.52 ? "text" : roll < 0.64 ? "photo" : roll < 0.74 ? "album" : roll < 0.82 ? "voice" : roll < 0.90 ? "file" : roll < 0.95 ? "sticker" : "link")
        let out = random.chance(0.35)
        let captioned = kind == "text" || kind == "link" || (kind != "sticker" && random.chance(0.4))
        let quote: Value = random.chance(0.18) ? .record(["sender": .string(random.pick(Self.names)), "text": .string(sentence(4..<14))]) : .null
        let link: Value = kind == "link" ? .record(["site": .string("Example News"), "title": .string(sentence(5..<11)), "text": .string(sentence(12..<28)), "photo": .string("photo:\(random.int(0..<4000))")]) : .null
        return .record([
            "id": .int(id), "kind": .string(kind == "link" ? "text" : kind), "out": .bool(out),
            "head": .bool(random.chance(0.5)), "tail": .bool(random.chance(0.5)),
            "sender": .string(random.pick(Self.names)), "hue": .int(random.int(0..<360)),
            "text": .string(captioned ? richText() : ""), "quote": quote, "link": link,
            "photos": .list((0..<4).map { _ in .string("photo:\(random.int(0..<4000))") }), "height": .int(random.int(140..<360)),
            "file": .string("Quarterly report \(random.int(1..<900)) final version.pdf"), "size": .int(random.int(2..<90)),
            "progress": .double(random.chance(0.6) ? 1 : (random.unit() * 100).rounded() / 100), "playing": .bool(false),
            "peaks": .list((0..<60).map { _ in .double((random.unit() * 100).rounded() / 100) }), "duration": .string("0:\(random.int(10..<59))"),
            "reactions": .list(random.chance(0.35) ? (0..<random.int(1..<6)).map { reaction($0) } : []),
            "edited": .bool(random.chance(0.1)), "time": time(), "day": .string(Self.days[min(7, max(0, day ?? 7))]),
        ])
    }

    mutating func richText() -> String {
        var text = sentence(3..<46)
        if random.chance(0.2) { text += " **" + sentence(1..<4) + "**" }
        if random.chance(0.12) { text += " [link](https://example.com/\(random.int(0..<999)))" }
        if random.chance(0.1) { text += " `let x = \(random.int(0..<99))`" }
        if random.chance(0.06) { text += " ||" + sentence(2..<5) + "||" }
        return text
    }

    mutating func messages(_ count: Int, from first: Int = 1, kinds: [String]? = nil) -> [Value] {
        (0..<count).map { index in message(first + index, kind: kinds.map { random.pick($0) }, day: index * 8 / max(1, count)) }
    }

    mutating func spans(_ count: Int) -> Value {
        .list((0..<count).map { index in
            var span: [String: Value] = ["text": .string(sentence(3..<16) + " ")]
            switch index % 7 {
            case 1: span["weight"] = .string("semibold")
            case 2: span["italic"] = .bool(true)
            case 3: span["code"] = .bool(true)
            case 4: span["link"] = .string("https://example.com/\(index)")
            case 5: span["strike"] = .bool(true)
            case 6: span["background"] = .string("accent@0.15")
            default: break
            }
            return .record(LoomRecord(span))
        })
    }

    mutating func article(_ id: Int) -> Value {
        let quote: Value = .record(["id": .string("code\(id)"), "code": .bool(true), "header": .string("Swift")])
        let code = (0..<random.int(3..<9)).map { "    let value\($0) = compute(\(random.int(0..<999)), \"\(random.pick(Self.words))\")" }.joined(separator: "\n")
        return .record([
            "id": .int(id), "sender": .string(random.pick(Self.names)), "hue": .int(random.int(0..<360)), "time": time(),
            "spans": spans(random.int(20..<60)), "code": .list([.record(["text": .string(code), "mono": .bool(true), "quote": quote])]),
            "reactions": .list((0..<random.int(2..<8)).map { reaction($0) }),
        ])
    }

    mutating func emojiMessage(_ id: Int) -> Value {
        let spans = (0..<random.int(12..<70)).map { _ -> Value in
            random.chance(0.5) ? .record(["text": .string(random.pick(Self.emoji)), "emoji": .string("emoji:\(random.int(0..<48))")]) : .record(["text": .string(sentence(1..<6) + " ")])
        }
        return .record(["id": .int(id), "sender": .string(random.pick(Self.names)), "hue": .int(random.int(0..<360)), "time": time(), "spans": .list(spans), "reactions": .list([])])
    }

    mutating func chat(_ id: Int) -> Value {
        let group = random.chance(0.4)
        return .record([
            "id": .int(id), "order": .int(id), "title": .string(random.pick(Self.names) + (group ? " team \(id)" : "")), "hue": .int(random.int(0..<360)),
            "online": .bool(random.chance(0.3)), "secret": .bool(random.chance(0.04)), "verified": .bool(random.chance(0.1)), "muted": .bool(random.chance(0.25)),
            "sent": .bool(random.chance(0.4)), "read": .bool(random.chance(0.6)), "time": time(), "typing": .string(""),
            "author": .string(group ? random.pick(Self.names) : ""), "text": .string(sentence(4..<24)), "mention": .bool(random.chance(0.05)),
            "unread": .int(random.chance(0.4) ? random.int(1..<2400) : 0), "pinned": .bool(id < 4),
        ])
    }

    mutating func chats(_ count: Int) -> [Value] { (0..<count).map { chat($0) } }

    mutating func tile(_ id: Int) -> Value {
        .record(["id": .int(id), "header": .bool(false), "title": .string(""), "photo": .string("photo:\(id % 4000)"), "hue": .int(random.int(0..<360)),
                 "video": .bool(random.chance(0.25)), "duration": .string("0:\(random.int(10..<59))"), "caption": .string(sentence(6..<24))])
    }

    mutating func tiles(_ count: Int, section: Int = 0) -> [Value] {
        var out: [Value] = []
        for id in 1...count {
            if section > 0, id % section == 1 {
                out.append(.record(["id": .int(1_000_000 + id), "header": .bool(true), "title": .string("\(Self.days[id / section % 7]), \(id / section + 1)"), "photo": .string(""), "hue": .int(0), "video": .bool(false), "duration": .string(""), "caption": .string("")]))
            }
            out.append(tile(id))
        }
        return out
    }

    mutating func emojiItems(_ count: Int, section: Int, animated: Double) -> [Value] {
        (0..<count).map { id in
            let header = section > 0 && id % section == 0
            return .record(["id": .int(id), "header": .bool(header), "title": .string(header ? "Set \(id / max(1, section) + 1)" : random.pick(Self.emoji)),
                            "animated": .bool(!header && random.chance(animated)), "bounce": .int(0), "hue": .int(random.int(0..<48)),
                            "premium": .bool(random.chance(0.15)), "tags": .string(sentence(3..<6).lowercased())])
        }
    }

    mutating func results(_ count: Int) -> [Value] {
        (0..<count).map { id in
            let kind = id % 40 == 0 ? "header" : random.pick(["link", "link", "file", "file", "media"])
            return .record(["id": .int(id), "kind": .string(kind), "title": .string(kind == "header" ? "SECTION \(id / 40 + 1)" : sentence(3..<9)), "text": .string(sentence(6..<22)),
                            "url": .string("https://example.com/articles/\(id)/a-very-long-path-that-truncates"), "photo": .string("photo:\(random.int(0..<4000))"),
                            "photos": .list((0..<4).map { _ in .string("photo:\(random.int(0..<4000))") }), "hue": .int(random.int(0..<360)),
                            "ext": .string(random.pick(["PDF", "ZIP", "MP3", "KEY"])), "progress": .double(random.chance(0.7) ? 1 : 0.3)])
        }
    }

    mutating func speakers(_ count: Int) -> [Value] {
        (0..<count).map { .record(["id": .int($0), "name": .string(Self.names[$0 % Self.names.count]), "hue": .int(random.int(0..<360)), "level": .double(0.1)]) }
    }

    mutating func stories(_ count: Int) -> [Value] {
        (0..<count).map { .record(["id": .int($0), "name": .string(Self.names[$0 % Self.names.count]), "hue": .int(random.int(0..<360)), "count": .int(random.int(1..<12)), "unseen": .int(random.int(0..<4)), "loading": .bool($0 % 6 == 5)]) }
    }
}
