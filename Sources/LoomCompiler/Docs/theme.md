# Theme: colours and fonts

The colour tokens with their light and dark values, colour values and modifiers, and the font styles. Read it before you pick a colour or a font.

[Colour tokens](#colour-tokens) · [Colour modifiers](#colour-modifiers) · [Theme values](#theme-values) · [Font styles](#font-styles)

A skin changes these values for a whole host (palette, font sizes, shared tokens, icon colour roles) and replaces contract components, without touching any screen: the `skins` topic.

## Colour tokens

Colours are theme tokens (`.accent`, `.secondary`, `.card`, …) or `"#rrggbb"`/`"#rrggbbaa"`. The engine's default theme defines these tokens; a host theme may add tokens or change values, and `loomc docs reference` lists the ones in effect.

| Token | Light | Dark | Use |
|---|---|---|---|
| `text` | `#000000` | `#ffffff` | Primary text and icons |
| `secondary` | `#8e8e93` | `#8e8e93` | Captions, section headers and footers |
| `muted` | `#6e6e73` | `#98989d` | Muted text, darker than `secondary` |
| `accent` | `#2481cc` | `#3e88f7` | Buttons, links, selection, progress fill |
| `accentText` | `#ffffff` | `#ffffff` | Text on `accent` |
| `background` | `#ffffff` | `#1c1c1e` | The page |
| `groupedBackground` | `#f4f4f5` | `#1c1c1e` | The page behind cards |
| `card` | `#ffffff` | `#242426` | Card surface |
| `surface` | `#f4f4f5` | `#2c2c2e` | Inset fields, list section headers, secondary buttons |
| `separator` | `#e3e3e8` | `#3a3a3c` | Dividers and default borders |
| `track` | `#e5e5ea` | `#3a3a3c` | Slider, progress and switch tracks |
| `overlay` | `#000000` at 40 % | `#000000` at 60 % | The scrim under a dialog |
| `red`, `green`, `orange`, `blue`, `yellow` | system | system | Status colours; `red` for destructive actions |
| `purple`, `pink`, `gray`, `teal`, `indigo` | system | system | Accents and charts |
| `white`, `black`, `clear` | fixed | fixed | `clear` is fully transparent |
| `systemBlue`, `systemTeal`, `systemOrange`, `systemYellow` | AppKit aqua | AppKit darkAqua | The system colours as AppKit resolves them; the host may replace them |

An unknown token or a malformed hex literal is a strict lint: an error in `loomc check`, a warning elsewhere, with the nearest known names. Standalone `loomc` checks names against this table; with a host profile only hex literals are checked, because the host may add tokens at run time.

**Document tokens.** `meta tokens = ["listGray": "secondary", "highlight": "background@0.25"]` sets theme tokens for this document only;
its colours, prelude components and the host's native controls (`fieldCaret`) read them.
Each value is a token, hex or `token@alpha` resolved against the host's theme, so it follows light, dark and palette changes; an unresolvable one is skipped.
Host chrome around the view (modal header, bar) does not see them.
`meta tokensState = "slot"` names a state slot holding a record of the same form that overrides `meta tokens`; the view reapplies it when the slot changes, and a host- or source-set initial value colours the first frame.

**Colour filter (host).** A host whose palette is filtered (a monochrome or tinted appearance) sets `theme.colorFilter = LoomColorFilter(saturation: 0…1, tint: 0xRRGGBB)`.
Loom applies it to every literal colour a document resolves, `"#rrggbb"` fills, gradients, mixes with literals and particle `color`/`colors`, through a luma matrix (Rec. 601 weights blended by saturation, then the tint scales each channel). Token colours are the host's: filter them in the palette the host passes, so both agree.
A filter change re-renders the view; an identity filter is stored as nil. Not filtered: images and particle `redRange`/`greenRange`/`blueRange`.

## Colour modifiers

- Every colour modifier (`color`, `background`/`fill`, `border`, `tint`, `pressColor`) takes `opacity: 0…1`: `.background(.accent, opacity: 0.12)` is a tinted fill that follows the theme's accent, `.border(.red, 1, opacity: 0.3)`.
- `light:` and `dark:` give a colour per theme: `.color(light: "#1c1c1e", dark: "#f2f2f7")`. Each side is a token or a literal; the renderer picks the side when it draws, so a theme switch needs no relayout.
- The same as expression functions, usable anywhere a colour goes (ternaries, records, gradient lists): `color(.accent, opacity: 0.12)`, `color(light: "#ffd166", dark: "#7a5a00", opacity: 0.5)`, `hsl(210, 60, 45)` and `hsl(h, s, l, a)` (CSS: hue in degrees, saturation and lightness in percent, alpha 0…1). With constant arguments they fold at compile time.
- `opacity:` multiplies the colour's own alpha; `color(.background, setAlpha: 1)` replaces it, so a translucent theme colour becomes opaque, and it still follows the theme. Use one or the other; a colour mixed from two others with `+` has no `setAlpha`.
- A colour value is a string: `"accent@0.12"` is a token with an opacity, `"#ffffff|#1c1c1e"` a light|dark pair. `"red.darker"` and `"accent.lighter"` darken or lighten a token (HSB brightness ×0.85 / ×1.15).
- `darker(c, amount)`, `lighter(c, amount)` and `mix(a, b, t)` derive colours from tokens or literals (`mix(.accent, .white, 0.3)`, `darker(.card, 0.08)`); they keep following the theme and compose with `opacity`. Their strings read `"accent*0.8"` (brightness ×0.8) and `"accent+white~0.3"` (30% of the way to white).
- A colour string has at most 64 characters and one `|`, and opacity is clamped to 0…1, so untrusted documents still reach only tokens and literals.

### background, fill, color, foreground

`background(.token)` (alias `fill`) for the surface, `color(.token)` (alias `foreground`) for text, icons and strokes.

### tint

`tint(.token)` for controls (switch track, slider, progress). On an `Image` it recolours any theme icon, SF Symbol or host image source picture as a template, bitmaps the host drew in a fixed colour included; on an `Svg` it recolours the whole drawing.

## Theme values

### theme.components, theme.key, theme.scale

`import theme`, then `state ink = [0, 0, 0, 1] from theme.components(.text)` holds the sRGB `[r, g, b, a]` (0…1) of a colour resolved against the view's theme, for a shader or native renderer argument that takes numbers. A list of colours gives a list of components: `theme.components([.text, .accent, "#ff000080"])`; a colour the theme doesn't know is `nil`.

`state themeKey = 0 from theme.key()` is an opaque integer that changes with the theme's colours, fonts or dark mode, for a cache key such as a Media name. It differs between launches: compare it, never store it.

`state scale = 2 from theme.scale()` is the backing scale the view renders at (2 on Retina, 1 on a standard display) and follows the window to another screen. Snap to device pixels with it (`floor(y * scale) / scale`) instead of taking a scale from the host library. Without a view, as in `loom test`, the state keeps its initial value.

Both are sources: they update when the view's theme changes (including a light/dark switch that only recolours), and a document that doesn't use them adds no theme listener.

## Font styles

`font(.style)` takes a theme style; `font(size: 15, weight: .semibold)` sets a size and weight directly. The engine's default theme defines:

| Style | Size | Weight |
|---|---|---|
| `largeTitle` | 26 | bold |
| `title` | 20 | semibold |
| `title2` | 17 | semibold |
| `headline` | 15 | semibold |
| `body` | 13 | regular |
| `callout` | 12 | regular |
| `subheadline` | 12 | regular |
| `caption` | 11 | regular |
| `footnote` | 10 | regular |

A host theme may add styles (such as `row`); `loomc docs reference` lists the ones in effect. An unknown style is a strict lint like an unknown colour token.
