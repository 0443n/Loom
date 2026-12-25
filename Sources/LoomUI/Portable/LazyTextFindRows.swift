import Foundation
import LoomCore

struct LoomLazyTextFindRow {
    let key: Value
    let texts: LoomRenderedTextSnapshot
    let paths: [[Int]?]
    let words: [LoomTextFindWord]
    let glyphs: Int

    fileprivate var size: Int {
        texts.segments.reduce(64) { $0 + $1.sourceRange.length + 64 } + words.reduce(0) { $0 + $1.text.utf8.count + 64 }
    }
}

struct LoomLazyTextFindBasis: Equatable {
    private let scope: LoomTextFindScope
    private let inputs: [Value]
    private let font: FontSpec
    private let foreground: ColorRef?
    private let locale: Locale?
    private let timeZone: TimeZone?
    private let themeIdentity: Int
    private let fontsRevision: Int
    private let scale: CGFloat
    private let visibilityGeneration: UInt64

    init(of list: Element, scope: LoomTextFindScope, in view: LoomView) {
        self.scope = scope
        inputs = view.runtime.textProjectionInputs(for: list)
        font = list.effectiveFont
        foreground = list.effectiveForeground
        locale = view.runtime.environment?.loomLocale
        timeZone = view.runtime.environment?.loomTimeZone
        themeIdentity = view.theme.identity
        fontsRevision = LoomTextMetrics.fontsRevision
        scale = view.layoutEngine.scale
        visibilityGeneration = view.textVisibilityGeneration
    }
}

final class LoomLazyTextFindRows {
    static let maximumSize = 1_048_576

    private weak var list: Element?
    private var basis: LoomLazyTextFindBasis
    private var rows: [Int: LoomLazyTextFindRow] = [:]
    private var room = maximumSize

    init(of list: Element, on basis: LoomLazyTextFindBasis) {
        self.list = list
        self.basis = basis
    }

    func holds(for list: Element, on basis: LoomLazyTextFindBasis) -> Bool {
        guard self.list === list, self.basis == basis else { return false }
        self.basis = basis
        return true
    }

    func row(at index: Int, glyphs: Int, projection: LoomTextFindProjection) -> LoomLazyTextFindRow? {
        guard let row = rows[index], row.glyphs <= glyphs, row.words.allSatisfy({ projection.localize?($0.key, $0.args) == $0.text }) else { return nil }
        return row
    }

    func keep(_ row: LoomLazyTextFindRow, at index: Int) {
        room += rows.removeValue(forKey: index)?.size ?? 0
        let size = row.size
        guard row.texts.isComplete, size <= room else { return }
        room -= size
        rows[index] = row
    }
}

extension LoomView {
    func hasOpenSpoiler(in element: Element) -> Bool { revealsText(of: element) || element.children.contains(where: hasOpenSpoiler) }

    func findRows(of list: Element, scope: LoomTextFindScope, projection: LoomTextFindProjection) -> LoomLazyTextFindRows? {
        guard onRenderedTextInvalidated != nil, projection.evaluate == nil, projection.image == nil else { return nil }
        let basis = LoomLazyTextFindBasis(of: list, scope: scope, in: self)
        if let textFindRows, textFindRows.holds(for: list, on: basis) { return textFindRows }
        let rows = LoomLazyTextFindRows(of: list, on: basis)
        textFindRows = rows
        return rows
    }
}
