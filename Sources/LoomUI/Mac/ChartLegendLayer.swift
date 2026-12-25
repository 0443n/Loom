import Foundation
import LoomGeometry
import LoomCore

final class ChartLegendLayer: LoomLayer, ChartLegendDisplaying {
    private struct ChipLayers {
        let box = LoomActionlessDelegate.layer()
        let sheen = LoomCAGradient()
        let label = LoomActionlessDelegate.layer()

        init() {
            box.masksToBounds = true
            sheen.masksToBounds = true
            sheen.startPoint = CGPoint(x: 0.5, y: 0)
            sheen.endPoint = CGPoint(x: 0.5, y: 1)
            sheen.colors = ChartLegendChip.Sheen.stops.map { LoomTheme.rgb(0xFFFFFF, CGFloat($0.alpha)) }
            sheen.locations = ChartLegendChip.Sheen.stops.map { NSNumber(value: $0.at) }
            box.addSublayer(sheen)
            box.addSublayer(label)
        }
    }

    private let state = ChartLegendState()
    var series: [ChartSeries] { state.series }
    var visibleMask: [Bool] { state.visibleMask }
    private var options: ChartOptions { state.options }
    private var theme: LoomTheme = .light
    private var palette = ChartPalette(theme: .light)
    private var chips: [ChipLayers] = []
    private(set) var chipFrames: [CGRect] = []

    override func commonInit() {
        super.commonInit()
        delegate = LoomActionlessDelegate.shared
    }

    func reset() {
        state.reset()
        chipFrames = []
        for c in chips { c.box.removeFromSuperlayer() }
        chips.removeAll()
    }

    static func measure(_ element: Element, maxWidth: CGFloat) -> CGSize {
        ChartLegendState.measure(series: element.style.series, maxWidth: maxWidth, textWidth: measureTitle)
    }

    static func measureChart(_ element: Element, maxWidth: CGFloat) -> CGSize? {
        ChartLegendState.measureChart(options: element.style.chartOptions, maxWidth: maxWidth, textWidth: measureTitle)
    }

    private static func measureTitle(_ title: String) -> CGFloat {
        ChartTextCache.measureWidth(title, size: ChartLegendChip.fontSize, weight: .medium)
    }

    override func configure(_ e: Element, theme: LoomTheme) {
        let s = e.style
        self.theme = theme
        self.palette = ChartPalette(theme: theme)
        state.configure(series: s.series, visible: s.chartVisible, options: s.chartOptions)
        autoreleasepool { renderLegend() }
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        if bounds.width > 0 { renderLegend() }
    }

    func renderLegend() {
        LoomLayerTransaction.begin(animated: false)
        defer { LoomLayerTransaction.commit() }

        let looks = ChartLegendChip.all(for: series, visible: visibleMask, width: bounds.width, glass: options.style.isGlass, dark: palette.isDark,
                                        measureTextWidth: Self.measureTitle)
        chipFrames = looks.map(\.frame)
        while chips.count < looks.count {
            let c = ChipLayers()
            addSublayer(c.box)
            chips.append(c)
        }
        for i in looks.count..<chips.count { chips[i].box.isHidden = true }

        let scale = max(1, contentsScale)
        for (i, look) in looks.enumerated() {
            let chip = chips[i]
            let color = palette.seriesColor(series[i], index: i, theme: theme)
            func shade(_ ink: ChartLegendChip.Ink) -> CGColor {
                ink.color(series: color, white: { LoomTheme.rgb(0xFFFFFF, CGFloat($0)) }, faded: { $0.copy(alpha: CGFloat($1)) ?? $0 })
            }
            chip.box.isHidden = false
            chip.box.frame = look.frame
            chip.box.cornerRadius = look.cornerRadius
            chip.box.borderWidth = look.borderWidth
            chip.box.borderColor = shade(look.border)
            chip.box.backgroundColor = look.isFilled ? color : nil
            chip.sheen.isHidden = look.sheen == nil
            if let sheen = look.sheen {
                chip.sheen.frame = sheen.frame
                chip.sheen.cornerRadius = sheen.cornerRadius
            }
            let img = ChartTextCache.label(look.title, size: ChartLegendChip.fontSize, weight: .medium, color: shade(look.text), scale: scale, space: rasterSpace)
            chip.label.contents = img?.image
            if let img {
                chip.label.contentsScale = scale
                chip.label.frame = look.labelFrame(size: img.size)
            }
        }
    }

    func hitChip(at point: CGPoint) -> Int? {
        ChartLegendLayout.hit(at: point, frames: chipFrames)
    }

    func toggle(index: Int) -> [String]? { state.change(index, solo: false, display: self) }
    func solo(index: Int) -> [String]? { state.change(index, solo: true, display: self) }

    func shakeChip(at index: Int) {
        guard chips.indices.contains(index) else { return }
        chips[index].box.shake(ChartLegendChip.shakeOffsets, duration: ChartLegendChip.shakeDuration, key: "chartLegendShake")
    }
}
