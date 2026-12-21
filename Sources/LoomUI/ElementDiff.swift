import Foundation

public enum LoomElementDiff {
    public typealias Row = [String: Any]

    public static func snapshot(_ rows: [Row]) -> [Row] {
        rows.map { row in
            var result = row.filter { ["id", "kind", "path", "frame", "text", "visible", "label", "role", "more"].contains($0.key) }
            if let style = row["style"] as? Row {
                result["style"] = style.filter { !$0.key.hasSuffix("From") }
            }
            return result
        }
    }

    public static func compare(_ before: [Row], _ after: [Row], points: Double = 0, color: Int = 0, limit: Int = 80) -> [Row] {
        func keyed(_ rows: [Row]) -> [(String, Row)] {
            var seen = [String: Int]()
            return rows.enumerated().map { index, row in
                let path = row["path"] as? String ?? "@\(index)"
                let key = row["id"] as? String ?? (row["kind"] as? String ?? "") + path
                let n = seen[key, default: 0]
                seen[key] = n + 1
                return (n == 0 ? key : key + "[\(n)]", row)
            }
        }
        let old = keyed(before), new = keyed(after)
        var remaining = Dictionary(old, uniquingKeysWith: { a, _ in a })
        var changes = [Row]()
        func add(_ change: Row) {
            if changes.count < limit { changes.append(change) }
            else if !changes.isEmpty { changes[changes.count - 1]["more"] = true }
        }
        for (key, row) in new {
            guard let prior = remaining.removeValue(forKey: key) else {
                add(["element": key, "added": row["frame"] ?? []])
                continue
            }
            var change: Row = ["element": key]
            if let a = prior["frame"] as? [NSNumber], let b = row["frame"] as? [NSNumber], a.count == 4, b.count == 4 {
                for (property, indices) in [("moved", 0..<2), ("resized", 2..<4)] where indices.contains(where: { abs(a[$0].doubleValue - b[$0].doubleValue) > points }) {
                    change[property] = [Array(a[indices]), Array(b[indices])]
                }
            }
            for property in ["kind", "visible", "text", "label", "role"] {
                let a = prior[property] as? NSObject ?? NSNull(), b = row[property] as? NSObject ?? NSNull()
                if !a.isEqual(b) { change[property] = [a, b] }
            }
            let a = prior["style"] as? Row ?? [:], b = row["style"] as? Row ?? [:]
            var colors = Row()
            for k in Set(a.keys).union(b.keys) where !k.hasSuffix("From") {
                let x = a[k] as? NSObject ?? NSNull(), y = b[k] as? NSObject ?? NSNull()
                if x.isEqual(y) { continue }
                if ["foreground", "tint", "background", "borderColor"].contains(k) {
                    if let l = channels(x), let r = channels(y), zip(l, r).allSatisfy({ abs($0 - $1) <= color }) { continue }
                    colors[k] = [x, y]
                } else { change[k] = [x, y] }
            }
            if !colors.isEmpty { change["recolored"] = colors }
            if change.count > 1 { add(change) }
        }
        for (key, row) in old where remaining[key] != nil { add(["element": key, "removed": row["frame"] ?? []]) }
        if before.last?["more"] as? Bool == true || after.last?["more"] as? Bool == true { add(["incomplete": true]) }
        return changes
    }

    static func channels(_ value: Any) -> [Int]? {
        guard let string = value as? String, string.hasPrefix("#"), [7, 9].contains(string.utf8.count),
              let hex = UInt32(string.dropFirst(), radix: 16) else { return nil }
        let rgba = string.utf8.count == 7 ? hex << 8 | 255 : hex
        return [24, 16, 8, 0].map { Int((rgba >> $0) & 255) }
    }
}
