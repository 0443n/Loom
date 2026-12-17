import Foundation

public struct LoomMarkdown {
    public var string: String
    public var bold: [NSRange]
    public var links: [(range: NSRange, target: String)]

    private static let linkKey = NSAttributedString.Key("LoomMarkdownLink")
    private static let boldKey = NSAttributedString.Key("LoomMarkdownBold")

    public static let linksOnly = "links"

    public static func needsParsing(_ text: String, bold: Bool = true) -> Bool {
        text.contains("[") || (bold && text.contains("**"))
    }

    private static func parseBold(_ text: String) -> LoomMarkdown {
        let source = text as NSString
        var output = ""
        var bold: [NSRange] = []
        var cursor = 0
        var offset = 0
        var inside = false
        while cursor < source.length {
            let marker = source.range(of: "**", range: NSRange(location: cursor, length: source.length - cursor))
            guard marker.location != NSNotFound else { break }
            let length = marker.location - cursor
            if length > 0 {
                output.append(source.substring(with: NSRange(location: cursor, length: length)))
                if inside {
                    if let last = bold.last, last.upperBound == offset {
                        bold[bold.count - 1].length += length
                    } else {
                        bold.append(NSRange(location: offset, length: length))
                    }
                }
                offset += length
            }
            cursor = marker.upperBound
            inside.toggle()
        }
        if cursor < source.length { output.append(source.substring(from: cursor)) }
        return LoomMarkdown(string: output, bold: bold, links: [])
    }

    public static func parse(_ text: String, bold detectBold: Bool = true) -> LoomMarkdown {
        guard needsParsing(text, bold: detectBold) else { return LoomMarkdown(string: text, bold: [], links: []) }
        if !text.utf8.contains(UInt8(ascii: "[")) { return parseBold(text) }
        let ns = text as NSString
        let out = NSMutableAttributedString()
        let open = UInt16(("[" as UnicodeScalar).value)
        var start = 0
        var i = 0
        while i < ns.length {
            guard ns.character(at: i) == open, let link = parseLink(ns, from: i + 1) else { i += 1; continue }
            if i > start { out.append(NSAttributedString(string: ns.substring(with: NSRange(location: start, length: i - start)))) }
            out.append(NSAttributedString(string: link.text, attributes: [linkKey: link.target]))
            i = link.end
            start = i
        }
        if start < ns.length { out.append(NSAttributedString(string: ns.substring(from: start))) }
        guard detectBold else {
            var links: [(NSRange, String)] = []
            out.enumerateAttribute(linkKey, in: NSRange(location: 0, length: out.length)) { v, r, _ in if let t = v as? String { links.append((r, t)) } }
            return LoomMarkdown(string: out.string, bold: [], links: links)
        }
        let s = out.string as NSString
        var offset = 0
        while offset < s.length {
            let opening = s.range(of: "**", range: NSRange(location: offset, length: s.length - offset))
            guard opening.location != NSNotFound else { break }
            offset = opening.upperBound
            let closing = s.range(of: "**", range: NSRange(location: offset, length: s.length - offset))
            if closing.location != NSNotFound {
                out.addAttribute(boldKey, value: true, range: NSRange(location: offset, length: closing.location - offset))
                offset = closing.upperBound
            }
        }
        var markers: [NSRange] = []
        var cursor = 0
        while cursor < s.length {
            let m = s.range(of: "**", range: NSRange(location: cursor, length: s.length - cursor))
            guard m.location != NSNotFound else { break }
            markers.append(m)
            cursor = m.upperBound
        }
        for m in markers.reversed() { out.deleteCharacters(in: m) }
        var bold: [NSRange] = []
        var links: [(NSRange, String)] = []
        let all = NSRange(location: 0, length: out.length)
        out.enumerateAttribute(boldKey, in: all) { v, r, _ in if v != nil { bold.append(r) } }
        out.enumerateAttribute(linkKey, in: all) { v, r, _ in if let t = v as? String { links.append((r, t)) } }
        return LoomMarkdown(string: out.string, bold: bold, links: links)
    }

    private static func parseLink(_ s: NSString, from: Int) -> (text: String, target: String, end: Int)? {
        let escape = UInt16(("\\" as UnicodeScalar).value)
        func next(_ c: UInt16, _ from: Int) -> Int? {
            var i = from
            while i < s.length {
                if s.character(at: i) == c, !(i > 0 && s.character(at: i - 1) == escape) { return i }
                i += 1
            }
            return nil
        }
        guard let close = next(UInt16(("]" as UnicodeScalar).value), from), close + 1 < s.length, s.character(at: close + 1) == UInt16(("(" as UnicodeScalar).value), let paren = next(UInt16((")" as UnicodeScalar).value), close + 2) else { return nil }
        func unescape(_ x: String) -> String {
            var r = ""
            var esc = false
            for c in x {
                if esc { r.append(c); esc = false } else if c == "\\" { esc = true } else { r.append(c) }
            }
            return r
        }
        return (unescape(s.substring(with: NSRange(location: from, length: close - from))), unescape(s.substring(with: NSRange(location: close + 2, length: paren - close - 2))), paren + 1)
    }
}
