import Foundation

extension VM {
    static let textRunLimit = 512
    private static let markRangeKeys: Set<String> = ["offset", "length", "text"]

    static func textRuns(_ text: String, marks: [Value], base: LoomRecord?) -> Value {
        let units = Array(text.utf16)
        let length = units.count
        guard length > 0 else { return .list([]) }
        var ranges: [(start: Int, end: Int, fields: LoomRecord)] = []
        var cuts: Set<Int> = [0, length]
        for mark in marks.prefix(collectionLimit) {
            guard case let .record(record) = mark, let offset = record["offset"]?.asInt, let count = record["length"]?.asInt,
                  offset >= 0, count > 0, offset < length else { continue }
            let (sum, overflow) = offset.addingReportingOverflow(count)
            let start = runBoundary(offset, units)
            let end = runBoundary(overflow ? length : Swift.min(length, sum), units)
            guard start < end else { continue }
            ranges.append((start, end, record))
            cuts.insert(start)
            cuts.insert(end)
        }
        let points = cuts.sorted()
        var spans: [Value] = []
        spans.reserveCapacity(Swift.min(points.count - 1, textRunLimit))
        var index = 0
        while index < points.count - 1 {
            let from = points[index]
            let last = spans.count == textRunLimit - 1
            let to = last ? length : points[index + 1]
            var fields: [String: Value] = [:]
            if let base {
                for (key, value) in base where !markRangeKeys.contains(key) { fields[key] = value }
            }
            for range in ranges where range.start <= from && points[index + 1] <= range.end {
                for (key, value) in range.fields where !markRangeKeys.contains(key) { fields[key] = value }
            }
            fields["text"] = .string(String(decoding: units[from..<to], as: UTF16.self))
            spans.append(.record(fields))
            if last { break }
            index += 1
        }
        return .list(spans)
    }

    private static func runBoundary(_ index: Int, _ units: [UInt16]) -> Int {
        guard index > 0, index < units.count, UTF16.isTrailSurrogate(units[index]), UTF16.isLeadSurrogate(units[index - 1]) else { return index }
        return index - 1
    }
}
