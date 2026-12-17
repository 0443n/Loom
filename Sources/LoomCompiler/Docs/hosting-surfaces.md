# Hosting surfaces

This part of [Hosting](hosting.md) covers host text layouts and native fonts, editable document text, hosted glass and glass groups, several ScrollViews in one view, rendered-text find, the visible-rect hook, elastic tab selection, gradient spaces, row thumbnails, contextual ink and glyph masks.

[Host text](#host-text) · [Editable document text](#editable-document-text) · [Glass](#glass) · [Other host hooks](#other-host-hooks) · [Layer hosts and windows](hosting-windows.md)

## Host text

### Host text layouts

**Host text.** With app trust supplied to the text system, a single span record can name a pre-shaped layout, for example `Text(spans: [["text": "Fallback", "host": "chat/message", "gen": 42]])`. Supply the final glyph origins with the pen offset, focus offset, the 4-point upward shift for big emoji, cutout shifts, and RTL quote shifts already included.
Register with `LoomHostText.shared.register` using the palette of the LoomView that draws the text (`loomView.theme.identity`). Always push `gen` with the host span record. Use the generation returned by `register` so Loom processes the push even when every other field is identical.
If `LoomHostTextLayout.init` returns `nil`, for example after an edit adds custom emoji, register a layout with `supported: false` and push its `gen`, or unregister the id and push a span without `host`. Leaving the old registration in place keeps its generation on screen.
On a palette switch, re-register every host id for the new palette before assigning the theme, with no layout pass between registration and theme assignment. Missing, unsupported or evicted registrations, layouts for a different palette, and trust below `.app` use the span's fallback text.

### Host text from spans

A host that needs a pre-shaped layout or a measurement doesn't have to build platform text. It hands the same span data a document takes: a `LoomRichText` (text plus `LoomRun` ranges), a base `FontSpec` and a base `ColorRef`.
- `TextSystem.shapeSpans(text, font:, color:, theme:, maxWidth:, alignment:, lineLimit:)` shapes the spans into a `LoomHostTextLayout` stamped with `theme.identity`. Colours resolve through the theme: tokens (`"accent"`), hex and `light|dark` pairs.
- A run's `weight`, `size`, `italic`, `mono`, `rounded` and `code` change its font, and `strike` strikes it through. `link` collects the link (in the `link` colour unless the run has one), and `emoji` leaves a clear placeholder whose rect goes to the layout's `emojis`.
- Runs with a `background`, `image`, `quote`, `spoiler`, `underline`, `badge` or `block` return `nil`; pass those spans to the document instead.
- `LoomTextMetrics.width(text, font:, trailingWhitespace:)` is the typographic width of one line. `hostSize(text, font:, maxWidth:, lineLimit:)` is the size of the host layout `shapeSpans` would make, and `lineFrames(text, font:, width:, lineLimit:)` the line frames of a wrapped paragraph.
- `drawingSize(text, font:)` and `containerSize(text, font:, width:)` are the platform's own string measurements (on macOS `NSAttributedString.size()` and a text container's used rect with its 5 pt line padding), for hosts that must keep a native layout's exact numbers. `lineHeight(font)` and `singleLineHeight(font)` are the host-text line metrics.
- A `FontSpec` with a `size` and no `style` resolves through the host fonts the platform layer installs with `LoomTextMetrics.setHostFonts { size, weight in … }` (Telegram installs its font family there), and otherwise through the system font. A `style` resolves through the theme passed in, or the light theme.
- `setHostFonts` moves `fontsRevision`; a host that caches measurements keys them on the spec and the revision.

### Host text actions

`layout.withActions([...])` attaches actions to a host layout: `LoomHostTextAction(range:id:payload:cursor:label:)` for a range such as a mention, `LoomHostTextAction(rect:id:payload:cursor:label:)` for a hotspot such as a code block's copy area.
A range takes its glyph rects, a hotspot a rect in the layout's coordinates inside the `Text` frame. `payload` is any Loom value, `cursor` a `cursor()` name (default `pointingHand`), `label` the accessibility label (a range defaults to its text).
Actions are live only under a view with `onTextAction` (the `input` topic). The pointer shows the action's cursor, even over a host `pointerCursor`. A click runs `tap` unless it made a selection, hovering runs `enter` and `exit`, and a right-click runs `menu` with `menuEvent` set.
Each action is an accessibility link whose press and show-menu run `tap` and `menu`. A host that filters clicks with `allowsHitTest` asks `loomView.textAction(at:)` for the id, payload, frame and cursor under a point.
Spoilers need no action: `loomView.concealsSpoiler(at:)` tells such a host whether a still concealed spoiler is under a point, and a revealed one is plain text again.
`layout.withSelectionGeometry(_:)` sets per-line drag and selection paint offsets, such as the inset of a right-to-left line in a quote, without a drawing decoration.

### Native fonts

A host can register exact AppKit fonts for named text styles through `LoomTheme.nativeFonts`. A matching style at its registered size uses the native font and standard-resolution smoothing. Other styles and sizes keep regular Loom font resolution.

## Editable document text

### Document text input

A `LoomView` made with `trust: .app, usesContextInk: true` can host an editor without a native text view. Set `documentTextInput` to an object that conforms to `LoomDocumentTextInput`.
The view then becomes the `NSTextInputClient` and the Services requestor, and routes keys, editing commands, drags and VoiceOver (`textArea` role, value, selection, lines) to it.
Edit menu actions reach it through the responder chain: cut, copy, paste, Paste and Match Style, delete, undo, redo, select all, the spelling panel and the spelling and substitution toggles; `validateItem` can set a menu item's state.
The property is weak: the host keeps the editor alive. The editor paints with `setContextualPaint(_:)` or `setContextualPaint(_:invalidating:)`, which do nothing on a view without context ink.
- **Ranges** are UTF-16 offsets. `rect(for:)` and `accessibilityRect(for:)` return view coordinates; the view converts them to the screen for the input method's candidate window.
- **Marked text.** `mark` replaces the marked range (or the selection) and selects inside it; an empty string cancels the composition. The view calls `unmark()` when it resigns first responder.
- **Drags.** The view registers `draggedTypes` and asks `dragOperation` and `performDrop` before its document's drop targets; `nil` means the input does not take the drag.

### TextKit 1 editor

`LoomTextKitEditor` is the stock `LoomDocumentTextInput`. It runs on macOS 10.13 and later on `NSTextStorage`, `NSLayoutManager` and `NSTextContainer`. A host that has its own TextKit 2 editor picks it with `if #available(macOS 12, *)` and falls back to this one.
```swift
let view = LoomView(document: Document(nodes: [Node(kind: .spacer)]), trust: .app, usesContextInk: true)
let editor = LoomTextKitEditor(attributes: [.font: font, .foregroundColor: color])
editor.textInset = CGSize(width: 8, height: 6)
editor.attach(to: view)
```
- **Attach** sets `documentTextInput`, `onHostPrimaryPointer`, `onKeyboardFocus` and `onHostLayout`; the text container follows the view width. `detach()` clears them.
- **Pointer.** Click, double-click word, triple-click paragraph, shift-click and drag-select with autoscroll. A press inside the selection drags the text: within the editor it moves as one undo step, elsewhere it copies, and on the Trash it deletes.
- **Text.** `attributedText`, `string`, `plainString(in:)`, `setAttributedText(_:undoable:)`, `replace(_:with:)`, `select(_:)`, `selection`, `contentSize` (size the view from `onTextChange`), `caretRect(at:)`, `caretIsUpstream`.
Keyboard and input-method text takes `typingAttributes`, which follow the caret like `NSTextView`.
- **Commands.** Inserting newlines and tabs, deleting by character, word, line and paragraph, every `move*` command with its `AndModifySelection` form, select all, cut, copy, paste, paste as plain text, delete, undo and redo.
Up and down keep the column. Left and right move visually on lines with right-to-left text; word and line-end moves follow the paragraph direction. A caret put at the end of a soft-wrapped line stays there (upstream affinity).
`commandHandler` runs first (send on Return), `commandValidator` answers menu validation and `keyHandler` sees key events before the input context.
- **Context menu.** `standardMenu(for:)` builds the plain-text `NSTextView` menu with AppKit's own titles and actions: spelling guesses with Ignore and Learn Spelling, Look Up, Cut, Copy, Paste, Paste and Match Style, Share (macOS 13 and later, with a selection), and the Spelling and Grammar, Substitutions, Transformations and Speech submenus; AppKit adds Services. `menuConfigurator(menu)` rearranges it the way an `NSTextView` delegate does (nil shows no menu), `menuProvider(event)` replaces it, `showsStandardMenu = false` turns it off and `acceptsTextServices = false` leaves the editor out of Services.
Every item works: the case transformations act on the selection or the word at the caret, Replace Quotes, Dashes and Text apply `textChecker` results to the selection (or all the text) as one undo step, and Smart Copy/Paste, Smart Links and Data Detectors are stored toggles (`smartInsertDeleteEnabled`, `isAutomaticLinkDetectionEnabled`, `isAutomaticDataDetectionEnabled`) reported through `onTextCheckingSettingsChange`.
- **Undo.** Typing and deleting coalesce until the selection moves; a composition is one step that restores the text before it. Calling the editor's `undoManager` directly is safe: it closes a pending typing group first. `shouldChangeText` can refuse any edit, including a committed composition.
- **Pasteboard and Services.** Copy and Services write the attributed selection (RTF and plain text). Paste, drops and Services replies are plain text in the typing attributes unless `allowsRichPaste` is on; `copyHandler` and `pasteHandler` replace both for custom formats. `pasteboard` defaults to the general pasteboard.
- **Spelling and substitutions.** `isContinuousSpellCheckingEnabled` and `isGrammarCheckingEnabled` (off by default) check edited paragraphs, skipping the word being typed until the caret leaves it, and draw dotted marks (`spellingMarkColor`, `grammarMarkColor`); `spellingMark(at:)` reads them.
Autocorrection, text replacement, smart quotes and smart dashes start from the system settings and apply after typing as their own undo steps. `textCheckingMenuTitles` localizes the three guess titles.
`textChecker` and `spellingGuesses` default to `NSSpellChecker`; `onTextCheckingSettingsChange` lets the host save the toggles.
- **Inline attachments.** `LoomTextInlineAttachment(identifier:size:baselineOffset:text:payload:)` reserves a fixed-size run that the editor does not draw; insert it with `insertAttachment(_:)` or `attachmentString(_:)`.
`attachmentFrames` and `onAttachmentFrames` give view-space frames after edits and layout (called only when they change), so the host can place its own layers or Loom media there. Copy writes the attachment's `text`.
- **Paint.** Selection (`selectionColor`, unemphasized when unfocused), the glyphs through `LoomContextText(layoutManager, container:, at:)`, spelling marks, a `placeholder` while empty, a drop caret and a blinking caret (`caretColor`, `caretWidth`, `caretBlinkInterval`, 0 to stop blinking).
`usesCalibratedTextDrawing` draws the text with subpixel positioning and antialiasing, and font smoothing only at 1x (`LoomContextText.calibrated()`), pixel for pixel like a text view that sets the same context flags. `backgroundColor` is mirrored into the view's layer.
Marked text is underlined with layout-manager temporary attributes, the selected clause thick. A blink redraws only the caret rect; caret, selection and focus changes redraw the old and new selection areas; text and layout changes redraw the view.
- **Writing direction.** `alignsParagraphsByWritingDirection` right-aligns every paragraph whose base direction resolves right to left (`LoomWritingDirection.resolvesRightToLeft`, Core Text's paragraph resolution, after an explicit `baseWritingDirection`) and sets the others to natural; `interfaceRightToLeft` right-aligns them all and the typing attributes. Caret moves follow the same resolution. A click on a mixed-direction line lands on the near edge of the glyph under the pointer in its run's direction, and past either end of the line on the line's start or end.
- **Host hooks.** `init(attributes:textContainer:)` takes the host's own `NSTextContainer` (line fragment shaping, its own `lineFragmentPadding`; `textContainerTracksViewWidth = false` keeps its size); `onProcessEditing` reports storage edits; `selectionFilter(proposed, current)` adjusts user and keyboard selections (not compositions); `insertionHandler(value, native)` wraps keyboard and input-method text so the host can change `typingAttributes` first; `allowsInputChanges` refuses typing, marking and unmarking while the host replaces the content; `allowsHistoryChanges` locks undo and redo and `onHistoryApplied` fires once per undo or redo; `pressHandler(event, point, native)` sees a primary click before the editor; `pasteboardHandler` takes a paste or Services reply first (images, files, custom formats); `onFocusChange` reports keyboard focus.
`acceptsFirstMouse` answers like `NSTextView` (a click in the selection of an inactive window goes through) and `firstMouseHandler(event, point)` accepts more; other Loom views keep accepting every first click. `breakUndoCoalescing()` closes the typing group before the host registers its own undo. Edits the host makes straight to `textStorage` move the selection like `NSTextView` (after the edit it shifts, overlapping it collapses to the edit's end) and redraw on the next turn without `onTextChange`.
Without a scroll view, `scrollsWithinBounds` makes the editor its own viewport: the host sizes the view up to its maximum height and the text scrolls inside it (`scrollOffset`, `maximumScrollOffset`, `scroll(to:)`, `onScrollOffsetChange`; every view-space rect, hit test and attachment frame follows the offset). The caret is kept visible, a shrinking text or a growing view clamps the offset, drag selection autoscrolls, and a trackpad gesture belongs to the editor only when it can scroll when the gesture begins, momentum included, with a rubber band past the ends that springs back over `scrollBounceDuration`; otherwise the wheel passes to the next responder (the outer list).
In a scroll view the view is the document: `onContentSizeChange` reports the text size (size the view there), and the caret is revealed through `revealHandler(rect)` (true when the host scrolled) or else `scrollToVisible`.
- **Not covered.** Find, the font and color panels and the Font submenu, writing-direction commands, grammar details in the menu, Translate and Search With (private AppKit items; a host adds its own), link and data detection while typing, and drags of files or images into the text.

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

### Rendered-text find

All find APIs run on the main thread. `LoomView.renderedTextSnapshot(maximumGlyphs:)` reads the existing renderer without performing layout. The immutable snapshot contains separate UTF-16 `segments`, a `generation`, and `omissions`; `isComplete` is false when content is not yet realized, work exceeds the glyph budget, or a rendering mode cannot be represented safely.
Do not present an incomplete snapshot as a whole-document result.

`snapshot.matches(query)` performs literal, case-insensitive search independently in each segment. Hidden ancestors, transparent runs, concealed spoilers, inline replacements, clipped-away glyphs and truncation tokens are excluded. Glyph-cluster geometry preserves ligatures, composed characters and bidirectional runs.
Scroll clipping affects `view.rects(for: match)` rather than the searchable text of an already-rendered row. Rectangles use the view's flipped coordinates and are clipped to its viewport. Custom host text, masks, rounded clipping, shader text and animated text modes can produce `unsupportedContent`; they are not approximated by searching the document's raw string.

`setFindHighlights(_:selected:color:selectedColor:)` and `clearFindHighlights()` manage an independent, viewport-limited overlay. They never alter ordinary selection or copy state. `reveal(match)` scrolls the actual match. Snapshot creation replaces the previous generation and clears its highlights.
Rendering, scrolling, text replacement, recycling, theme changes and spoiler revelation invalidate snapshots; `isCurrent(snapshot)` and result operations reject stale IDs. `onRenderedTextInvalidated` coalesces notifications onto the next main-queue turn. Rebuild the snapshot and overlays there; never cache glyph rectangles across updates.

For an app-trusted lazy vertical list, `makeTextSearch(in:query:projection:)` starts an opt-in `LoomLazyTextSearch`. Call `advance(maximumRows:)` on successive main-queue turns, or `cancel()`. Each batch stops after at most 64 rows and checks an 8 ms deadline between rows. Each row has a 2,048-element limit; a search has a 1,048,576-glyph and 16,384-result limit.
A single row is not preempted during layout. `status` distinguishes `searching`, `complete`, `incomplete`, `invalidated` and `cancelled`; only `complete` is a whole-list result.

The search projects one row at a time through the production runtime, layout and renderer, retaining only logical matches, not all rows or layouts. It does not activate sources, actions, native controls, live host libraries or row-resource bindings.
`LoomTextFindProjection` explicitly supplies read-only localization, pure-function and image lookups when needed; these callbacks must be deterministic and side-effect-free, and return nil for unsupported requests. No live host callback is inherited automatically. Resource-bound rows, unsupported controls or effects and exhausted budgets yield `incomplete`.
Nested horizontal tables and fixed-frame media slots are supported; hosted native text is not searched. Existing revealed spoiler state is copied only from a matching live text layer; recycled spoilers remain concealed.

While a lazy search is alive, only the row containing ordinary selection is protected from recycling. Cancellation, invalidation and deallocation release that protection; no historical selected rows accumulate. Hidden host views, interaction-hidden content, inactive fit alternatives and lists inside pagers are rejected rather than projected.
Logical matches survive viewport recycling, not relevant content, width, theme, row reordering or reveal-state changes. `search.reveal(match)` realizes and validates the selected row before returning a fresh rendered match. `search.renderedMatch(_:in:)` maps a logical result to a current snapshot without realizing it.
An opaque `location(of:)` can be used with a replacement search's `match(at:)` to preserve the same row, text path and UTF-16 range across a rebuild. A host should still handle failure when the text changed or disappeared.

### Visible rect

`LoomView.onVisibleRectChange = { rect in … }` reports the view's `visibleRect` whenever it changes while the view is in a window: live and programmatic scrolls of every enclosing `NSClipView` (bounds), frame changes of the view and every ancestor (a row moving inside its table), deduplicated, and once when set or attached.
A host that culls content to what is on screen uses it instead of observing `NSClipView` notifications itself; nil stops observing, and leaving the window stops reports.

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

### Contextual ink

`LoomView(…, trust: .app, usesContextInk: true)` and `LoomContextInk(document:)` draw a small document straight into the host's `CGContext` (inside `draw(_:)`) instead of building layers, in Loom's top-down coordinates.
- Drawn: backgrounds, rounded and per-corner borders, `Circle`, clips, `Path`, `Text` (one line of plain text, measured and drawn with the same text system as `LoomView`, so stacks place its neighbours without host-supplied sizes;
  `LoomContextInk.prepare(…, fonts:)` overrides theme fonts by style name, as `LoomTheme.nativeFonts` does) and `gradient` (linear by `angle` or `start`/`end`, and `radial`, with `stops`).
- Masks: `mask { views }` by the subtree's alpha (a gradient `Rect` fades text out), `mask("circle")`, `mask("capsule")`, `mask(path:)` and `mask(image:)`.
- `Image` from theme images or SF Symbols in every content mode but slicing, with `tint` and `cornerRadius`; a name only a `LoomImageSource` handles draws nothing.
- `draw` returns false, and the host draws nothing for the document, when it holds anything else: opacity, transforms, shadows, shaders, conic, shimmer, wallpaper or `space` gradients, shimmer and row masks, sliced images or checkmarks.
- `draw(in:dirtyRect:)` draws only into the current `NSGraphicsContext`'s `CGContext` and returns false for any other context.
  For a bare context (a layer's `draw(in:)`, a bitmap context, a host text decoration) call `draw(in: context, dirtyRect: rect, flipped: isFlipped)` on `LoomContextInk` or `LoomContextPaint`: it installs an `NSGraphicsContext` for the duration of the draw, so AppKit fills and text land in that context.
  Pass `flipped: true` when the context's CTM already runs top-down (as in a flipped view or a layer with `isGeometryFlipped`); the CTM itself is left to the caller.

### Glyph masks for native renderers

A native renderer that needs a glyph shape the document chose (a refraction source, a mask) reads it from its element instead of drawing text itself.

The document puts the text and a font record into the value the control already reads (a property of its element or a record the host hands it), for example `["glyph": digit, "font": ["size": 34, "weight": "bold", "design": "rounded"]]`, and the control calls `LoomGlyphMask.make(text, font: record["font"], scale: backingScale)` when it changes.
It returns the glyph outlines filled white on black as an 8-bit grey bitmap (`bytes`, `width` × `height` pixels, rows top to bottom, no padding) and `rect`, the bitmap's frame in points around the text's horizontal centre and baseline (y down), padded 2 px and snapped to pixels. Upload `bytes` as an `r8Unorm` texture; masks are cached per text, font and scale.
The font record is the one `text.measure` takes (`size`, `weight`, `design`, `monospaced`, `digits`, `features`).
