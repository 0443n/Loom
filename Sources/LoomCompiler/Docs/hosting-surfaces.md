# Hosting surfaces

The rest of the host guide after `hosting`: host text layouts and native fonts, hosted glass and glass groups, several ScrollViews in one view, elastic tab selection, gradient spaces and row thumbnails. Read it when you write the Swift side of a host.

[Host text](#host-text) · [Glass](#glass) · [Other host hooks](#other-host-hooks)

## Host text

### Host text layouts

**Host text.** With app trust supplied to the text system, a single span record can name a pre-shaped layout, for example `Text(spans: [["text": "Fallback", "host": "chat/message", "gen": 42]])`. Supply the final glyph origins with the pen offset, focus offset, the 4-point upward shift for big emoji, cutout shifts, and RTL quote shifts already included.
Register with `LoomHostText.shared.register` using the palette of the LoomView that draws the text (`loomView.theme.identity`). Always push `gen` with the host span record. Use the generation returned by `register` so Loom processes the push even when every other field is identical.
If `LoomHostTextLayout.init` returns `nil`, for example after an edit adds custom emoji, register a layout with `supported: false` and push its `gen`, or unregister the id and push a span without `host`. Leaving the old registration in place keeps its generation on screen.
On a palette switch, re-register every host id for the new palette before assigning the theme, with no layout pass between registration and theme assignment. Missing, unsupported or evicted registrations, layouts for a different palette, and trust below `.app` use the span's fallback text.

### Native fonts

A host can register exact AppKit fonts for named text styles through `LoomTheme.nativeFonts`. A matching style at its registered size uses the native font and standard-resolution smoothing. Other styles and sizes keep regular Loom font resolution.

## Glass

### Hosted glass

- **Hosted glass.** When the host sets `LoomUIContext.makeGlass`, the glass is the host's native glass view: its layer sits first in the view's own layer, so the children draw above it and the view's clip, mask, opacity, transform, scrolling and animations carry it, while the view stays a subview of the LoomView hidden from hit testing (real window, key state and appearance).
  The native view decides the glass modes (for example liquid glass, a blur fallback, a solid fill). Without a glass factory (for example in tests) the glass is cloned Core Animation layers of an `NSGlassEffectView` (or a 20 pt backdrop blur before macOS 26). It is stored as a `backdrop` record.

### glassGroup rules

`glassGroup(spacing: 0)` hosts the `.glass` views under the view in one shared glass container (the host's `LoomUIContext.makeGlassGroup`, for example an `NSGlassEffectContainerView` with liquid glass): one backdrop pass for all of them instead of one per glass, as Apple recommends for many glass shapes,
and the members' effect views sit in the container instead of a host view each. Hosts without `LoomUIContext.makeGlassGroup` ignore groups.
- The container's layer is first in the view's own layer, so every member draws below everything inside the view.
- A member joins only when it is not `clip:`, not masked, not `interactive`, and has no hidden, faded, transformed (beyond translation), clipping, masked or animating layer between it and the group.
- `spacing: 0` keeps the look of separate glass: shapes never blend. A member that overlaps an earlier one (closer than 0.5) goes to a second container above the first (up to three), so glass drawn over other glass (a price pill on a glass card) stays above it, and a member under earlier content of the group stays standalone.
- A `pressScale` on an ancestor springs the pooled glass about the pressed view's centre over 0.3 s while its frame stays put.

`glassGroup(spacing: 5)` is the blending mode for any positive spacing. Nearby shapes blend and overlapping shapes can merge into one. Eligible descendants share one container above the group's own hosted glass and paint layers and below its children. The nearest enclosing group owns the membership. Loom visits a nested group's children separately.
The shared container stacks members in document order, in Liquid Glass and in the blur fallback, so order overlapping members in the document the way they should stack.
- A member declares `glass`. A member and each intervening element must be free of clipping (including clipping corner shapes and glass `clip: true`), masks (including `mask: group` and `maskContent`), shaders, opacity below 1, opacity or transform keyframes, scale, rotation, matrix transforms, anchors and cube transforms. Layout translation with offsets is allowed.
  Interactive glass can join the group. Glass descendants of an interactive member stay standalone and follow their ancestor's press. An intervening non-interactive glass ancestor is allowed when it is also a member of the same group.
- Declared backgrounds (including clear), gradients, shimmer, wallpaper, non-glass backdrops or materials, blur, blend modes, borders, dashed strokes, shadows, hover or press backgrounds, rasterization, particles, replication, paths, raised routing and physics exclude an element and its descendants. Background, blur and shadow opacity keyframes also exclude them.
  Scrolls, lists and pagers also exclude them. Rect, circle, divider, image and SVG elements block their descendants. A document with an active transform composer uses standalone glass for positive-spacing groups.
- Transient animations, press feedback, and theme refresh preserve blending membership. A press leaves placement unchanged. Both kinds of group apply ancestor `pressScale` to the member's glass as a transform.
  Retiring and exiting members leave the container immediately even if their content animates out, unless the member's glass says `fadesOut: true`: then it stays in the container, out of membership, placement and presses, fades with its exit (`transition("|fade/0.2")`, the view's own fade, or the update's animation) and leaves when the fade ends.
  A render during a spacing-zero press can still move a member back to standalone glass under the spacing-zero animation eligibility rules.
- Coincident native shapes with ambiguous layer matches keep local control feedback and skip the pooled glass transform. A shape that joins mid-press starts unpressed. An appearance replacement replays the held press when the new ghost resolves to a native layer.
  Placement while held retains the current press transform until the next press event, which uses the held frame and anchor if a delayed placement is pending.
- Placement in blending groups uses group coordinates aligned to whole device pixels. A joining member starts at the displayed position and bounds and follows an active geometry animation on the member or an ancestor below the group. Joining ignores running transform animations. Later geometry changes follow a newly started position or bounds curve, including its delay.
  An animated `.offset` translation goes through `renderMotion` and places the glass immediately at the model frame. An interrupted placement restarts at the displayed glass frame. Structural row motion, additive residuals, and non-unit layer or animation speeds use immediate placement.
  When multiple eligible geometry curves run together, the placement uses the one with the latest end time.
- A placement that follows a Core Animation spring uses the cubic Bézier (0.5, 1.133, 1, 1) over the spring response `2π·sqrt(mass/stiffness)`. Non-merging mode always uses 0.22 s ease-out for animated placements.
- A host can press a member's glass directly with `LoomView.pressGlass(id:transform:motion:)`, so child controls keep their own press feedback.

### Several ScrollViews in one view

`firstScroll()`, `scrollPosition()`, `setScrollPosition(_:)` and `setScrollInsets(top:bottom:)` act on the first vertical ScrollView in document order. A document with several (the tabs of a `Pager`, a list and a side panel) gives each an `.id` and reaches it by that id.
- `scrollElement(id:)` finds the vertical ScrollView with that id (nil when there is none); the answer is cached until the document adds or removes a ScrollView. `scroll(id:toOffset:animated:)` moves it; `scroll(_:toOffset:animated:)` takes the element.
- `scrollPosition(of:)` and `scrollPosition(id:)` read the first visible row key and its offset; `setScrollPosition(_:in:)` and `setScrollPosition(_:inScrollWithID:)` hold it for that ScrollView only, so rows merged above one list keep its place while another list holds its own. The hold ends when that ScrollView is scrolled by the user or by `scroll(…)`.
- `.contentInsets(top:bottom:)` and `.scrollerInsets(top:bottom:)` on a ScrollView inset it from the document (the `lists` topic); a ScrollView with its own `.contentInsets` ignores `setScrollInsets`, which still applies to the first ScrollView without them.
- `addScrollObserver` and `addLiveScrollObserver` report every ScrollView; compare `element.style.id` to pick yours.
- `nativesFollowAncestorScale = true` makes hosted natives follow a static `.scale` of an ancestor (a pinch that scales a page): a native, or the media container of a ScrollView, is placed at its unscaled frame and gets a layer transform equal to the scale about the ancestor's anchor, so its pixels scale instead of its frame.
  A scale of a view between a native and its ScrollView is not followed. Off by default.

## Other host hooks

### Elastic tab selection

A host that installs `LoomTabGroup` can opt an individual document into elastic selection with `meta tabGroupElasticSelection = true`, alongside its existing `tabGroup` and `tabGroupState` metadata. It is off when omitted or false; it does not change other tab groups or segments.

The named group stretches with the pointer only while its state has `reorder: false` and Reduce Motion is off. Press and release use the glass lift springs. Dragging follows both axes, including movement below the selection threshold and beyond the first or last tab.
The lifted selection lens adds one-third of the container's translation in each axis, compensated for its scale; tab slots and selection targets do not move in layout coordinates.

Release and animated cancellation spring back. Nonanimated cancellation, selection replacement, item or size changes, hiding, detachment and accessibility display changes reset immediately. Reordering-enabled groups keep their existing behavior, including quick selection drags.
This option uses the group's existing layer and works with native or fallback selection lenses; it does not require `glass(interactive: true)`.

### Gradient spaces

`gradient(space:"name", samples: 8)` fills the element with a vertical gradient whose colours the host gives in its own coordinates.
`LoomView.setGradientSpace("name", offset:, color:)` registers a function from a y in the host's space to a colour, and the element's `samples` colours (2 to 64) are that function at `offset + top + height * i / (samples - 1)`, where `top` is the element's top in the LoomView, evenly spaced from top to bottom.
`setGradientSpaceOffset("name", offset)` moves the space (call it on every scroll step of a host table) and resamples only the bound gradients, without a document update or render; a render resamples the gradients whose element moved or resized, and `removeGradientSpace("name")` clears them. Without a registered space the element is clear.
The view keeps the function, so capture the host weakly. Scrolls inside the document do not resample.

### Row thumbnails

- `mask("row")` marks a row container. While a coloured `mask("thumb")` icon is inside it, the element renders as one masked group over the nearest ancestor background, 1 pt deeper than its frame, and the icon is a 16-bit bitmap in the window's colour space, so Core Animation dithers it like a native row thumbnail.
  In an sRGB window nothing is dithered, so the icon stays 8-bit and the row is not grouped; otherwise it costs nothing.
- A `LoomImageSource` image gets the same treatment when the source returns true from `drawsRowThumbInWindowSpace(name)` (default false), so a host source delivers plain images and the engine converts them; the conversion follows window colour-space changes.

### Glyph masks for native renderers

A native renderer that needs a glyph shape the document chose (a refraction source, a mask) reads it from its element instead of drawing text itself.

The document puts the text and a font record into the value the control already reads (a property of its element or a record the host hands it), for example `["glyph": digit, "font": ["size": 34, "weight": "bold", "design": "rounded"]]`, and the control calls `LoomGlyphMask.make(text, font: record["font"], scale: backingScale)` when it changes.
It returns the glyph outlines filled white on black as an 8-bit grey bitmap (`bytes`, `width` × `height` pixels, rows top to bottom, no padding) and `rect`, the bitmap's frame in points around the text's horizontal centre and baseline (y down), padded 2 px and snapped to pixels. Upload `bytes` as an `r8Unorm` texture; masks are cached per text, font and scale.
The font record is the one `text.measure` takes (`size`, `weight`, `design`, `monospaced`, `digits`, `features`).

### Releasing a hosted view

`LoomView.releaseNative(id:)` (or `releaseNative(for: element)`) hands a live `Media` control's view to the host, for a flight into another window or surface: it returns the view and from then on Loom never sets its frame, opacity, transform, hidden state, mask or superview again, through updates, context refreshes, the element's removal and the `LoomView`'s teardown.
Loom strips what it put on the view (followed animations, its clip mask, followed opacity, the playback slot) at release, and the element stays empty while it lives; an element created later (the same `Media` shown again) gets a fresh control from the factory. The host owns the view: reparent it right away.

### Drawer

`LoomDrawer(content: view, motion: .named("desktop", milliseconds: 230))` shows a `LoomView` the host built (its own document, trust, images, layers and libraries, such as a `.user` page from a package)
as a full-height panel at the leading edge (trailing in right-to-left) above another view, with a black scrim behind it: `drawer.present(in: window.contentView)`.
- The panel is `min(maximumPanelWidth, width - minimumGap)` wide (304 and 36 by default) and follows resizes; the child keeps its view, state, focus and anchors (`popoverAnchor(id:)`) through resizes and the slide. `replaceContent(_:)` swaps the page in place.
- It slides in on `motion.enter` while the scrim goes from 0 to `scrimOpacity` (0.32), and `dismiss()` slides back on `motion.exit` from wherever the slide is, then removes the drawer and calls `onDismiss`.
  `LoomDrawerMotion.named` knows `desktop` (cubic 0.16,0.72,0.24,1 in, 0.4,0,0.8,0.4 out), `easeInOut`, `easeOut`, and otherwise easeOut in, easeIn out; Reduce Motion (`LoomDrawer.reducesMotion`) makes both instant.
- Escape and a click outside the panel dismiss it; while it is open other key presses without Command are swallowed. Presenting a drawer removes any other drawer in the same view.
- The slide runs on the child's layer, so a test that pauses the child with `LoomTestAnimationClock` samples it frame by frame.

### Window overlays

- **Above the window.** `view.presentWindowOverlay(document, initialState:, images:, layers:)` puts a second document above everything in the presenter's window (over sibling native views such as a hosted card), clipped to the window content and event-less, at the presenter's theme (`syncTheme()` after a change) and at most its trust.
  It is removed by `close()` or when the presenter leaves its window. `overlay.rect(ofElement: id, in: source)` gives an element's rect of any `LoomView` in the overlay's coordinates, to fly a sticker from a grid tile to a card.
- **Across windows.** `LoomOverlayWindow(document:, screenFrame: LoomOverlayWindow.spanning([sourceRect, windowFrame]), level:)` is a borderless, transparent, click-through window for a transition between two windows; `show(above: target)` orders it at the target's level.
  `borrow(view, at: frame)` moves a live native view (a call's video or Metal surface) into it without re-creating it, and `close()` gives every borrowed view back to its superview, frame and place.
- **Snapshots of other views.** `LoomSnapshotImages.capture(view, maximumPointSize: 72)` renders a view of any window once into a `CGImage`; `LoomSnapshotImages` serves such images by name (`set(image, for: "source")`, with an optional `fallback` source) to `Image("source")`.

### Child documents

A screen can place another document as one of its views, with its own runtime, state, handlers, pointer state, clocks, image source, hosted layers and native views:
the host registers it once, `view.childDocuments["wallet.card"] = LoomChildDocument(document: card, trust: .user, context: cardContext, images: stickerFrames, layers: stickerLayers)`, and the document writes `Media("wallet.card", state: ["balance": balance, "title": title]).frame(width: 340, height: 200).id("card")`.
- The child is a `LoomView` the engine creates when the element appears, sizes to the element's frame and removes with it; it moves, clips and follows transitions like any hosted `Media`.
  Without a `.frame` height it is as tall as its document lays out at the given width; it keeps its view and state through theme changes and takes the parent's theme.
- `state:` (the `embedState` property) is a record whose fields are written into the child's state slots of the same names when the view is created and whenever a field changes (one update of the child per change); other child state is the child's own.
- The host reaches the child with `view.childView(id: "card")` (a `LoomView`): `runtime.handle(name, args)` calls its `on` handlers and `runtime.value(of:)` reads its state, synchronously.
- The child runs at the lower of `LoomChildDocument.trust` (default `.user`) and the parent's trust, and sees only the context, libraries, images, media and layers given to `LoomChildDocument`, never the parent's. `configure` runs on each new child view for anything else (a pointer-transform reference, a native-control factory).
