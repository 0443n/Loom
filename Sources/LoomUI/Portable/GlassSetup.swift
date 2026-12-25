import LoomCore

public enum LoomGlassSetup {
    public static var baseTint: ((LoomTheme, _ appearance: String?) -> LoomColor?)? {
        didSet {
            #if os(macOS) && !LOOM_PORTABLE
            LoomMetalGlass.contentsChanged()
            #endif
        }
    }
}
