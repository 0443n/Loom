import AppKit
@testable import LoomUI

extension TextSystem.AttributedParagraph {
    init(_ source: NSAttributedString, blocks: [TextSystem.AttributedParagraphBlock] = [], embeddedRanges: [NSRange] = [],
         underlineRanges: [NSRange] = [], undecoratedRanges: [NSRange] = []) {
        self.init(LoomCoreTextBackend.Label(input: source), blocks: blocks, embeddedRanges: embeddedRanges,
                  underlineRanges: underlineRanges, undecoratedRanges: undecoratedRanges)
    }
}

extension TextSystem {
    static func shapeAttributedParagraph(_ text: NSAttributedString, width: CGFloat, lineLimit: Int? = nil, truncationReserve: CGFloat = 0,
                                         blocks: [AttributedParagraphBlock] = [], defaultFont: NSFont? = nil, topLeadingCutout: CGSize? = nil) -> AttributedParagraphShape {
        shapeAttributedParagraph(LoomCoreTextBackend.Label(input: text), width: width, lineLimit: lineLimit, truncationReserve: truncationReserve,
                                 blocks: blocks, defaultFont: defaultFont, topLeadingCutout: topLeadingCutout)
    }
}
