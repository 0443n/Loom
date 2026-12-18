import Foundation

enum LoomUnicode {
    static let zeroWidthJoiner: Unicode.Scalar = "\u{200D}"
    static let emojiPresentationSelector: Unicode.Scalar = "\u{FE0F}"

    static func call(_ fn: Builtin, _ args: ValueBuffer) -> Value {
        let first = args.first ?? .null
        if fn == .fromCodepoints {
            return fromCodepoints(first)
        }
        guard let text = first.asString, text.utf8.count <= VM.stringLimit else { return .null }
        switch fn {
        case .splitWhitespace:
            let parts = text.split(whereSeparator: { $0.isWhitespace })
            guard parts.count <= VM.collectionLimit else { return .null }
            return .list(parts.map { .string(String($0)) })
        case .codepoints:
            guard text.unicodeScalars.count <= VM.collectionLimit else { return .null }
            return .list(text.unicodeScalars.map { .int(Int($0.value)) })
        case .emojiStripSkinTone:
            return VM.string(withoutSkinTone(text))
        case .emojiWithSkinTone:
            guard args.count > 1, let modifier = args[1].asString, modifier.utf8.count <= VM.stringLimit else { return .null }
            return VM.string(withSkinTone(text, modifier))
        case .emojiNormalize:
            return VM.string(normalizedEmoji(text))
        default:
            return .null
        }
    }

    static func fromCodepoints(_ value: Value) -> Value {
        guard let items = value.asList, items.count <= VM.collectionLimit else { return .null }
        var scalars = String.UnicodeScalarView()
        for item in items {
            guard let code = VM.exactInt(item), code >= 0, code <= Int(UInt32.max),
                  let scalar = Unicode.Scalar(UInt32(code)) else { return .null }
            scalars.append(scalar)
        }
        return VM.string(String(scalars))
    }

    static func withoutSkinTone(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 != emojiPresentationSelector && !$0.properties.isEmojiModifier
        }))
    }

    static func withSkinTone(_ text: String, _ modifier: String) -> String {
        var result = ""
        var installed = false
        for scalar in text.unicodeScalars {
            if scalar == zeroWidthJoiner {
                result.append(modifier)
                installed = true
            }
            result.unicodeScalars.append(scalar)
        }
        if !installed {
            result.append(modifier)
        }
        return result
    }

    static func normalizedEmoji(_ text: String) -> String {
        var result = ""
        var needsSelector = false
        for scalar in text.unicodeScalars {
            if needsSelector, !scalar.properties.isVariationSelector, !scalar.properties.isEmojiModifier {
                result.unicodeScalars.append(emojiPresentationSelector)
            }
            result.unicodeScalars.append(scalar)
            needsSelector = scalar.properties.isEmoji && !scalar.properties.isEmojiPresentation
        }
        if needsSelector {
            result.unicodeScalars.append(emojiPresentationSelector)
        }
        return result
    }
}
