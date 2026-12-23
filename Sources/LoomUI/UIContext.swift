import Foundation
import LoomCore
import LoomGeometry

public struct LoomUIContext {
    #if DEBUG
    public struct LiveAppearance {
        let theme: (LoomTheme) -> LoomTheme
        let observe: (@escaping () -> Void) -> LoomLiveRevisions.Subscription

        public init(theme: @escaping (LoomTheme) -> LoomTheme,
                    observe: @escaping (@escaping () -> Void) -> LoomLiveRevisions.Subscription) {
            self.theme = theme
            self.observe = observe
        }
    }

    public var liveAppearance: LiveAppearance?
    #endif
    public var theme: LoomTheme
    public var localize: (String) -> String
    public var locale: Locale?
    public var timeZone: TimeZone?
    public var nativeControls: Set<NodeKind>
    public var makeNativeControl: LoomNativeControlFactory?
    public var measureNativeControl: LoomNativeControlMeasure?
    public var previewNativeControl: LoomNativeControlPreview?
    public var makeGlass: LoomGlassFactory?
    public var makeGlassGroup: LoomGlassGroupFactory?
    public var usesFrameTimers = false
    public var maximumElements = LoomRuntimeLimits.elements
    public var virtualizesLists = true
    public var libraries: LoomLibraries = .standard
    public var format: ((String, [Value]) -> String?)?
    public var textMenu: LoomTextMenuPresenter?
    public var profiler: LoomProfiler?
    public var copyText: LoomTextCopier?
    public var copyAttributedText: LoomAttributedTextCopier?

    public func makeEnvironment() -> LoomEnvironment {
        ContextEnvironment(self)
    }

    public init(theme: LoomTheme, localize: @escaping (String) -> String, nativeControls: Set<NodeKind> = [], makeNativeControl: LoomNativeControlFactory? = nil, measureNativeControl: LoomNativeControlMeasure? = nil) {
        self.theme = theme
        self.localize = localize
        self.nativeControls = nativeControls
        self.makeNativeControl = makeNativeControl
        self.measureNativeControl = measureNativeControl
    }
}

final class ContextEnvironment: LoomEnvironment, LoomTextFontProvider, LoomSpanTextLayout, LoomSeedObserver {
    var onSeed: ((Int) -> Void)?
    func seed(_ value: Int) { onSeed?(value) }
    var theme: LoomTheme {
        didSet { detachedTextSystem?.theme = theme }
    }
    weak var textSystem: TextSystem?
    private var detachedTextSystem: TextSystem?
    let localize: (String) -> String
    let locale: Locale?
    let timeZone: TimeZone?
    var loomLocale: Locale { locale ?? LoomEnvironmentDefaults.locale }
    var loomTimeZone: TimeZone { timeZone ?? LoomEnvironmentDefaults.timeZone }
    let format: ((String, [Value]) -> String?)?
    init(_ context: LoomUIContext) {
        self.theme = context.theme
        self.localize = context.localize
        self.locale = context.locale
        self.timeZone = context.timeZone
        self.format = context.format
    }
    func localized(_ key: String) -> String { localize(key) }
    func formatted(_ key: String, _ args: [Value]) -> String? { format?(key, args) }
    func loomTextFont(style: String, weight: String?, size: CGFloat?) -> LoomFont? {
        theme.font(FontSpec(style: style, size: size, weight: weight))
    }
    func loomSpanTextSize(_ spans: Value, style: Style, maxWidth: CGFloat, lineLimit: Int?) -> (size: CGSize, lines: Int)? {
        if let textSystem {
            detachedTextSystem = nil
            return textSystem.spanSize(spans, style: style, maxWidth: maxWidth, lineLimit: lineLimit)
        }
        let detached = detachedTextSystem ?? TextSystem(theme: theme, hostTextRegistry: nil)
        detachedTextSystem = detached
        return detached.spanSize(spans, style: style, maxWidth: maxWidth, lineLimit: lineLimit)
    }
}
