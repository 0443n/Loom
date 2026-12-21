import Foundation

public final class LoomLayoutSession {
    public let runtime: LoomRuntime
    public let engine: LayoutEngine

    public init(document: Document, state: [String: Value] = [:], measurer: TextMeasurer,
                environment: LoomEnvironment? = nil, libraries: LoomLibraries? = nil,
                trust: LoomTrust = .untrusted, imageSizes: ((String) -> CGSize?)? = nil) {
        runtime = LoomRuntime(document: document, environment: environment, initialState: state,
                              lazy: false, libraries: libraries ?? .standard, trust: trust,
                              spanTextLayout: measurer as? LoomSpanTextLayout, imageSizes: imageSizes)
        engine = LayoutEngine(measurer: measurer)
    }

    public func layout(in viewport: CGSize) -> Element {
        _ = runtime.flush()
        engine.layout(runtime.root, in: viewport)
        return runtime.root
    }
}

public extension Element {
    var textRuns: LoomParsedSpans {
        let s = style
        if s.markdown.isEmpty {
            switch s.spans {
            case .null: return LoomParsedSpans(plain: s.rawText)
            case let .spans(parsed): return parsed
            default: return LoomParsedSpans(LoomSpans.parse(s.spans))
            }
        }
        if s.spans.isNull && s.markdown == LoomRichMarkdown.mode {
            return LoomParsedSpans(LoomRichMarkdown.parse(s.rawText))
        }
        let spans = s.spans.isNull ? Value.spans(LoomParsedSpans(plain: s.rawText)) : s.spans
        return LoomParsedSpans(LoomSpans.parse(spans, markdown: s.markdown, boldInk: s.markdownInk,
                                               linkWeight: s.markdownLink))
    }
}
