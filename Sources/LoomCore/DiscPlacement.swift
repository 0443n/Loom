import Foundation

struct LoomDiscPlacement {
    static let cellLimit = 20_000
    static let obstacleLimit = 64
    static let workLimit = 2_000_000

    enum Term {
        case size
        case distance(Double, Double)
        case room(Double)
        case gap(spacing: Double, overlap: Double, cap: Double)
        case balance(Double, Double)
        case align(Double)
        case noise(Int)
    }

    struct Weighted {
        let term: Term
        let weight: Double
        let times: Double
    }

    let width: Double
    let height: Double
    let xs: [Double]
    let ys: [Double]
    let rects: [Double]
    let discs: [Double]

    static func call(_ spec: Value) -> Value {
        guard case let .record(r) = spec,
              let size = numbers(r["size"]), size.count == 2, size[0] > 0, size[1] > 0,
              let rectList = boxes(r["rects"], width: 4),
              let discList = boxes(r["discs"], width: 3),
              let (xs, ys) = candidates(r, width: size[0], height: size[1]) else { return .null }
        let placement = LoomDiscPlacement(width: size[0], height: size[1], xs: xs, ys: ys, rects: rectList, discs: discList)
        let terms = weighted(r["terms"]) ?? []
        guard xs.count * (rectList.count / 4 + discList.count / 3 * (2 + terms.count)) <= workLimit else { return .null }
        switch r["mode"]?.asString {
        case "nearest":
            guard let to = numbers(r["to"]), to.count == 2, let inset = r["inset"]?.asDouble, let clearance = r["clearance"]?.asDouble else { return .null }
            let reach = r["reach"]?.asDouble
            return placement.nearest(to[0], to[1], reach: reach, inset: inset, clearance: clearance).map { .list([.double($0.0), .double($0.1)]) } ?? .null
        case "best":
            guard let limit = r["limit"]?.asDouble, let minimum = r["min"]?.asDouble,
                  let room = numbers(r["room"]), room.count == 3,
                  let ease = numbers(r["ease"]), ease.count == 3,
                  !terms.isEmpty else { return .null }
            return placement.best(limit: limit, minimum: minimum, room: room, ease: ease, terms: terms).map { .list([.double($0.0), .double($0.1), .double($0.2)]) } ?? .null
        default:
            return .null
        }
    }

    static func candidates(_ r: LoomRecord, width: Double, height: Double) -> ([Double], [Double])? {
        if let points = r["points"], !points.isNull {
            guard case let .list(items) = points, items.count <= cellLimit else { return nil }
            var xs: [Double] = [], ys: [Double] = []
            for item in items {
                guard let p = numbers(item), p.count == 2 else { return nil }
                xs.append(p[0])
                ys.append(p[1])
            }
            return (xs, ys)
        }
        guard let step = r["step"]?.asDouble, step > 0, step.isFinite, let margin = r["margin"]?.asDouble, margin.isFinite, width.isFinite, height.isFinite else { return nil }
        let columns = ((width - 2 * margin) / step).rounded(.down) + 1
        let rows = ((height - 2 * margin) / step).rounded(.down) + 1
        guard columns >= 1, rows >= 1 else { return ([], []) }
        guard columns * rows <= Double(cellLimit), margin + step > margin, height - margin + step > height - margin, width - margin + step > width - margin else { return nil }
        var xs: [Double] = [], ys: [Double] = []
        var rowsLeft = Int(rows) + 1
        var y = margin
        while y <= height - margin {
            rowsLeft -= 1
            guard rowsLeft >= 0 else { return nil }
            var x = margin
            while x <= width - margin {
                guard xs.count < cellLimit else { return nil }
                xs.append(x)
                ys.append(y)
                x += step
            }
            y += step
        }
        return (xs, ys)
    }

    static func numbers(_ value: Value?) -> [Double]? {
        guard case let .list(items)? = value, items.count <= 8 else { return nil }
        var out: [Double] = []
        for item in items {
            guard let d = item.asDouble, d.isFinite else { return nil }
            out.append(d)
        }
        return out
    }

    static func boxes(_ value: Value?, width: Int) -> [Double]? {
        guard let value, !value.isNull else { return [] }
        guard case let .list(items) = value, items.count <= obstacleLimit else { return nil }
        var out: [Double] = []
        out.reserveCapacity(items.count * width)
        for item in items {
            guard let n = numbers(item), n.count == width else { return nil }
            out.append(contentsOf: n)
        }
        return out
    }

    static func weighted(_ value: Value?) -> [Weighted]? {
        guard case let .list(items)? = value, items.count <= 16 else { return nil }
        var out: [Weighted] = []
        for item in items {
            guard case let .record(t) = item, let kind = t["term"]?.asString, let weight = t["weight"]?.asDouble else { return nil }
            let times = t["times"]?.asDouble ?? 1
            let term: Term
            switch kind {
            case "size": term = .size
            case "distance":
                guard let to = numbers(t["to"]), to.count == 2 else { return nil }
                term = .distance(to[0], to[1])
            case "room":
                guard let cap = t["cap"]?.asDouble else { return nil }
                term = .room(cap)
            case "gap":
                guard let spacing = t["spacing"]?.asDouble, let overlap = t["overlap"]?.asDouble, let cap = t["cap"]?.asDouble else { return nil }
                term = .gap(spacing: spacing, overlap: overlap, cap: cap)
            case "balance":
                guard let to = numbers(t["to"]), to.count == 2 else { return nil }
                term = .balance(to[0], to[1])
            case "align":
                guard let width = t["width"]?.asDouble, width > 0 else { return nil }
                term = .align(width)
            case "noise":
                guard let seed = t["seed"]?.asInt else { return nil }
                term = .noise(seed)
            default: return nil
            }
            out.append(Weighted(term: term, weight: weight, times: times))
        }
        return out
    }

    static func noise(_ seed: Int) -> Double {
        var z = UInt64(bitPattern: Int64(seed)) &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }

    func rectRoom(_ x: Double, _ y: Double) -> Double {
        var room = Double.greatestFiniteMagnitude
        var i = 0
        while i < rects.count {
            let minX = rects[i], minY = rects[i + 1], maxX = rects[i] + rects[i + 2], maxY = rects[i + 1] + rects[i + 3]
            room = min(room, hypot(min(max(x, minX), maxX) - x, min(max(y, minY), maxY) - y))
            i += 4
        }
        return room
    }

    func nearest(_ tx: Double, _ ty: Double, reach: Double?, inset: Double, clearance: Double) -> (Double, Double)? {
        let innerWidth = width - 2 * inset, innerHeight = height - 2 * inset
        guard innerWidth >= 0, innerHeight >= 0 else { return nil }
        let maxX = inset + innerWidth, maxY = inset + innerHeight
        var best: (Double, Double)?
        var distance = Double.greatestFiniteMagnitude
        for i in xs.indices {
            let x = xs[i], y = ys[i]
            let d = hypot(x - tx, y - ty)
            if d < distance, reach.map({ d <= $0 }) ?? true, fits(x, y, inset: inset, maxX: maxX, maxY: maxY, clearance: clearance) {
                best = (x, y)
                distance = d
            }
        }
        return best
    }

    func fits(_ x: Double, _ y: Double, inset: Double, maxX: Double, maxY: Double, clearance: Double) -> Bool {
        guard x >= inset, x < maxX, y >= inset, y < maxY else { return false }
        var i = 0
        while i < rects.count {
            let minX = rects[i], minY = rects[i + 1], rx = rects[i] + rects[i + 2], ry = rects[i + 1] + rects[i + 3]
            if hypot(min(max(x, minX), rx) - x, min(max(y, minY), ry) - y) < clearance { return false }
            i += 4
        }
        i = 0
        while i < discs.count {
            if hypot(discs[i] - x, discs[i + 1] - y) < discs[i + 2] { return false }
            i += 3
        }
        return true
    }

    func best(limit: Double, minimum: Double, room: [Double], ease: [Double], terms: [Weighted]) -> (Double, Double, Double)? {
        var best = -Double.greatestFiniteMagnitude
        var result: (Double, Double, Double)?
        for index in xs.indices {
            let x = xs[index], y = ys[index]
            let edgeRoom = min(min(x, width - x), min(y, height - y))
            var sc = min(limit, edgeRoom / room[0])
            let obstacleRoom = rectRoom(x, y)
            sc = min(sc, obstacleRoom / room[1])
            var i = 0
            while i < discs.count {
                sc = min(sc, hypot(discs[i] - x, discs[i + 1] - y) / room[2] - discs[i + 2])
                i += 3
            }
            let edgeGap = edgeRoom - room[0] * sc
            sc *= ease[0] + ease[1] * min(1, max(0, edgeGap / ease[2]))
            guard sc >= minimum else { continue }
            var score = 0.0
            for t in terms {
                score += t.weight * feature(t.term, x, y, sc, index, edgeRoom: edgeRoom, obstacleRoom: obstacleRoom) * t.times
            }
            if score > best {
                best = score
                result = (x, y, sc)
            }
        }
        return result
    }

    func feature(_ term: Term, _ x: Double, _ y: Double, _ sc: Double, _ index: Int, edgeRoom: Double, obstacleRoom: Double) -> Double {
        switch term {
        case .size:
            return sc
        case let .distance(px, py):
            return hypot(x - px, y - py)
        case let .room(cap):
            return min(min(edgeRoom, obstacleRoom), cap)
        case let .gap(spacing, overlap, cap):
            var gap = Double.greatestFiniteMagnitude
            var i = 0
            while i < discs.count {
                gap = min(gap, hypot(discs[i] - x, discs[i + 1] - y) - spacing * (discs[i + 2] + sc))
                i += 3
            }
            return gap < 0 ? gap * overlap : min(gap, cap)
        case let .balance(bx, by):
            var mx = x * sc * sc, my = y * sc * sc, mw = sc * sc
            var i = 0
            while i < discs.count {
                let w = discs[i + 2] * discs[i + 2]
                mx += discs[i] * w
                my += discs[i + 1] * w
                mw += w
                i += 3
            }
            return hypot(mx / mw - bx, my / mw - by)
        case let .align(w):
            var aligned = 0.0
            var i = 0
            while i < discs.count {
                aligned += max(0, 1 - abs(discs[i + 1] - y) / w)
                aligned += max(0, 1 - abs(discs[i] - x) / w)
                i += 3
            }
            return aligned
        case let .noise(seed):
            return LoomDiscPlacement.noise(seed &+ index)
        }
    }
}
