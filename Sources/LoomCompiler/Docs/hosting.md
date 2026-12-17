# Hosting

How a host embeds documents: native views over and under Loom's layers, click routing, the text menu, rendered-text find, pointer lock, hosted media that follows animations, host switches on `LoomView` and the particles engine.
Host text, native fonts, hosted glass and glass groups, several ScrollViews in one view, gradient spaces and the other host hooks are in `hosting-surfaces`. Read it when you write the Swift side of a host; a document author needs only the reference topics.

[Native views and click routing](#native-views-and-click-routing) · [Hosted media](#hosted-media) · more in `hosting-surfaces`: Host text, Glass, Other host hooks

## Native views and click routing

### aboveNatives details

`aboveNatives()` (or `aboveNatives(cond)`) draws the view and its subtree above every native view of the screen (hosted `Media`, text fields, search fields, native scroll hosts). Without it, Loom layers always draw under native views, so a bottom panel over a hosted native block is hidden.
Inside a horizontal `ScrollView` or `HList` (not a `Pager`, and not one inside a vertical `ScrollView`) the raised part follows the scrolled tile, is clipped to its clipping ancestor (`.cornerRadius(6).clip()` on the tile) and to the strip's viewport, and keeps the tile's taps, hover and wheel: a caption over a hosted video tile is ordinary markup.
Hosted playback controls in such a strip stop once their tile leaves the strip's viewport (no slack), within one visibility scan.
A layer-hosting native view (a Metal capture surface whose layer is the view's own) is hosted as is: Loom attaches it to the `LoomView` (window, superview, frame from the slot, a non-empty `visibleRect` while on screen), never adds subviews to it or replaces its layer, masks it to the tile and the strip, and stacks raised siblings above it;
give its control `hitPolicy = .none` to keep clicks for the tile.
- **How it draws.** The subtree's layers move into one extra layer-backed view that the screen keeps above its native subviews, created only while such a view is shown. Native views inside the subtree move into that view too.
  The nearest `clip()` ancestor still clips it (with its corner radius), and the view goes away when the subtree is removed or hidden (an animated removal fades it out first). Ancestors' opacity, transforms and masks don't apply to it.
- **Text fields.** Native fields inside the subtree move into the raised view with it. A sheet that holds its own fields does not need the modifier; a dialog that must cover a sheet's fields does.
- **Clicks.** Clicks over the subtree's painted parts (anything with a background, border, shadow, effect or `onTap`, and every leaf view) go to the screen; clicks anywhere else, including the subtree's transparent stacks and spacers, reach the native views below.
- **In scrolls.** Inside a `ScrollView` or `List` the modifier is ignored: scrolled content keeps drawing under natives, so put the panel outside the scroll: `ZStack(alignment: .bottom) { ScrollView { … }; SelectPanel().aboveNatives() }`.
  A host whose page scrolls natively (a view with `nativeScrolling` and responsive scrolling, or `mediaFollowsScroll`) can opt in with `LoomView.aboveNativesInScrolls = true`: then an `aboveNatives()` subtree inside one vertical `ScrollView` (not a `List`, a horizontal scroll or a scroll inside another scroll,
  which still ignore it) draws in a raised view inside that scroll's native container, above the scroll's hosted views, and scrolls with the rows: `ScrollView { ZStack(alignment: .topLeading) { Media("avatar").frame(width: 100, height: 100); EditButton().aboveNatives() } … }` keeps Loom buttons and pills over a hosted view in the same page. Clicks follow the same painted rule;
  the nearest `clip()` inside the scroll clips it, and the scroll's viewport clips it like the rows.
- **Document-order lifting over media.** When the screen opts in with `LoomView.liftsContentOverMedia` and `LoomView.mediaFollowsScroll`, document order works without the modifier inside a vertical `ScrollView`: a view declared after a hosted `Media` in the same row (a later sibling of the media or of one of its ancestors,
  below the lazy row) whose frame overlaps the media's frame draws above it, for example a time pill in `ZStack(alignment: .bottomTrailing) { Media(…); TimePill() }`. A later `if` or non-lazy `for` counts by the views it shows, so `if selecting { Checkbox(…) }` after the media lifts the checkbox.
  It draws in its own layer-backed view inside the scroll's media container, above the hosted views and below the host's `mediaScrollOverlay`, at content coordinates. Not lifted: content declared before the media;
  content that doesn't overlap it; siblings up to and including the last later sibling that is or holds a `Media` (only content after the last media at a level is lifted, and that media lifts it too where it overlaps); content under an ancestor in the row with `pressScale`, opacity below 1, scale, rotation or a transform (those would not apply to the lifted copy);
  rows that are a single `Media`. A lifted view moves like the hosted views (snapped, or eased over the update's animation), and its ancestors' opacity, transforms and masks don't apply to it; the nearest `clip()` ancestor inside the scroll still clips it.
  There are two planes only: a `Media` declared after lifted content still draws under it, and a `Media` inside a lifted subtree stays with the scroll's other hosted views. The environment variable `TG_LOOM_SCROLL_MEDIA_ORDER=0` turns document-order lifting off.
- **Click-through.** With `LoomView.passesThroughUnpainted` (opt-in; give the view a clear `backgroundToken`) a click over no painted and no interactive element reaches the view under the `LoomView` (the same painted rule, plus any `onTap`, `onDrag`, `onPress`, `onScroll`, `onMagnify`, `onRotate`, `onDoubleTap`, `onMenu`, drop handler, scroll or list;
  `Media` slots and spacers don't count), so a row-wide document over a native view does not take that view's clicks or context menu. Drag-and-drop destinations are not guaranteed to follow this hit test. A `ScrollView` or `List` keeps every click in its frame, so a scroll-rooted page passes nothing through.

### belowNatives details

`belowNatives()` (or `belowNatives(cond)`) is the mirror of `aboveNatives()`: the view and its subtree draw in a layer plane under every hosted native view, including natives the host sank below the document with a negative `zPosition`.
Use it for a window backdrop or material that must sit under native video views, which an ordinary first child cannot do because it draws over them.
- **How it draws.** The subtree renders into its own anchor layer inside one `LoomBelowView`, a layer-backed subview created on first use and removed when the last such view leaves. Its layer sits at `LoomView.belowPlaneZ` (-1000), under the document and under any host `zPosition` above that. A document without the modifier creates nothing.
- **Clipping and motion.** The nearest `clip()` ancestor clips it (with its corner radius), as for `aboveNatives()`. Ancestors' opacity, transforms and masks don't apply to it, and its frame follows the view's laid-out frame.
- **Clicks.** The plane never takes a click: a click over it reaches the `LoomView`, so `onTap`, hover and menus of the subtree work as usual, and natives above it keep theirs.
- **Where it is ignored.** Inside a `ScrollView`, `List`, `HList` or lazy container, and inside an `aboveNatives()` or `belowNatives()` ancestor, the view draws in place. A view with both modifiers keeps `aboveNatives()`. Hosted native views inside a `belowNatives()` subtree are not lowered: they stay in the screen's native stack above the plane.
- **Glass.** A `.glass(...)` view in the plane draws its material there, under the natives.

### hitThrough details

`hitThrough()` (or `hitThrough(cond)`) makes the view and everything under it event-less for the click routing of raised and pass-through views: a click over its painted parts reaches the native views below an `aboveNatives()` subtree, and a `passesThroughUnpainted` view lets it through (for example an edge fade drawn over a native list).
Taps, hover and menus of Loom elements are not affected: give the view no handlers.
It does not change hosted natives: a native view keeps taking the clicks over it.
The host makes a native click-transparent per control with `LoomNativeControl.hitPolicy`.
`.view` (default) lets the whole view take clicks. `.none` makes it click-transparent: `ZStack { Media("video") }.onTap { … }` then delivers the click, hover, menu and wheel to the document under the video, whatever the native view's own `hitTest` does, inside scrolled containers and raised planes too.
A native or Loom view under a `.none` native still takes the click. `.subviews` lets only the view's subviews take clicks, so a control that spans a whole card but draws one opaque part takes clicks on that part and the rest reaches the card's `onTap`.

### Text interaction overlays

In an app-trusted document, `meta textInteractionOccluder = "overlay-id"` blocks pointer text selection, links, spoilers and implicit text menus when the element with that ID comes first in pointer hit order. Use it on an overlay with its own pointer action. Explicit `.onMenu` targets keep the same pointer ordering as without the occluder.
A container whose pointer ordering must honour its children's z-index can use `meta hitTestDepthContainer`.

### Native paragraph clicks

A host that sets `LoomView.nativeParagraphAttributedText` gets native-paragraph clicks: a click on a link opens it, a click on a spoiler reveals it, and a click on the text itself never takes focus.
A plain click on such a text (no link, no spoiler, no selection) reaches the nearest tappable view under it, so `ZStack { Text(spans: section) }.onTap { … }` unfolds a caption section while its links keep opening; a click with no tappable view under it does nothing.

### Text menu

**Text menu.** Right click or Control-click on a `Text` shows the host's text menu (`LoomUIContext.textMenu`).
- **Which texts:** a text with its own `onLink` (headers, footers, linked texts) gets it anywhere in its text box. A `selectable()` text without one gets it only over a link or while it holds a selection; elsewhere its `onMenu` container's menu shows. Other texts never get it.
- **What it acts on:** with no selection in the text, the word under the pointer (the whole link over a link) is what the menu copies. A selectable text also selects and draws it. Past the end of a line the whole text is used.
- **Precedence:** a text's own `onMenu` wins over the text menu, and the text menu wins over its containers' `onMenu`.
- **Copy:** the menu's Copy and Cmd+C go through `LoomUIContext.copyText` when the host sets it.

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

### Menus and drags in the host

`onMenu { actions }`: runs on right click, Control-click and VoiceOver "show menu" over the view; the nearest one under the pointer wins, and Control-click never taps. While it runs, `LoomView.menuEvent` holds the triggering event, so the host can show a menu at it.

Menu pointer tracking resolves `menu.<index>` rows from the current view tree once per movement. Hover uses the row bounds, and the highlight uses the inset bounds.

For a native Return shortcut, set `LoomMenuEntry.key` with `LoomMenuNavigation.returnKeyEquivalent(key:modifiers:)`, passing the native `NSMenuItem.keyEquivalent` and modifier mask. It accepts Return (`"\r"`) and keypad Enter (`"\u{3}"`), formats the control/option/shift/command symbols in that order, and returns `nil` for other keys. Pass the same formatted string in the menu's display record.

Return and keypad Enter match either Return label with exactly the specified control/option/shift/command modifiers; Caps Lock, numeric-pad and function flags do not change the match. The first enabled, selectable item without a submenu in the active menu level wins. A matching repeated key is consumed without invoking it again.
Without a matching shortcut, unmodified Return retains selected-item activation and submenu navigation; a modified Return is consumed without activating an unrelated highlighted item. Hosts should omit hidden native items and refresh entries when native availability or shortcut metadata changes. Existing letter shortcuts are unchanged.

The host can change the drag threshold with `LoomView.dragThreshold` (opt-in, default 3): `0` starts the drag on the first moved pixel, so a 1 pt press-move-release is a drag, not a tap. A document sets it for one view with `.dragThreshold(points)` (the input topic); the view-wide value stays the slop of every other tap.

### Pointer lock and input capture

A document with `onLook` locks the pointer by itself on a click (see `onLook` in input); the host only adds what the engine can't know:
- **Notice.** Set `LoomView.inputCaptureHint` to the localized "Press Esc to exit" text. The engine shows it as a pill at the top of the view when the lock starts and fades it after 2.5 s; `showInputCaptureHint()` shows it again, for example when the host gives a game keyboard focus, and losing focus hides it. Without a text the pointer never locks, so a lock always comes with the notice.
- **Window routing.** If the window routes events before the view (a chat list's swipe-to-reply or back navigation), offer the view mouse moves, drags, scrolls, magnify, rotate and swipe while it is first responder: `routeCapturedPointer(event)` takes them while the pointer is locked.
  Without a lock, `capturesGesture(event)` says whether the document has an `onScroll`, `onSwipe`, `onMagnify` or `onRotate` under the event; latch that answer at a gesture's first event and send the gesture with `deliverCapturedGesture(event)`, which reaches only those handlers and never scrolls anything.
- **Release.** The engine releases on Esc, focus loss, key, occlusion, sheet, app and window changes, menus and modals, and when the view leaves the window or stops playback. `releasePointerLock()` and `LoomView.releaseActivePointerLock()` release it from the host; `pointerLocked` tells whether this view holds it. Only one view holds the lock at a time.

## Hosted media

### Media hosting

Content the host draws: the host's media factory (`LoomView.media`) turns the name into a native view, for example an animation or a sticker player; the name's format (schemes, suffixes) is the host's. Without a factory, or for a name the factory doesn't know, the box stays empty. The element's `.color(...)` reaches the factory, so a host can tint with it.
The name can follow state (`Media(playing ? "\(id):play" : "\(id):still")` with `.onHover { playing = hovering }`), and the factory updates the view in place. Rigid; the size comes from `.frame`. Never flattened into a row bitmap.
Inside a rounded clipping container (`.cornerRadius(r).clip()`) the view is masked to the container's rounded rect when it reaches a corner (with the container's `curve: "continuous"` corners on macOS 10.15 and later), unless the host view has its own layer mask;
inside a horizontal `ScrollView` it is masked to the scroll view's viewport when it crosses its edge, and a click on a masked-away part doesn't reach it.
A control that draws outside its own frame (an effect that expands over the whole card) returns true from `drawsOutsideFrame` (default false): it is always masked to every clipping ancestor, square ones included, so whatever it draws stays inside the card's shape; combine it with `hitPolicy = .subviews` so only its opaque part takes clicks.
`.padding` insets the hosted view (and the host's measured width) from the element's frame.
A host control that returns true from `followsAncestorMotion` (default false; every other hosted view is left as it is) follows the animations that its ancestors' layers run while it is placed at the final frame: `x`/`y` and scale keyframes (with their `since:` start), a spring or eased `offset`/`scale` change (not a press scale or a swipe reveal, which have their own handling,
and a rotation or blur: `rotation` keyframes and changes become an additive transform about the ancestor's centre sampled along their curve, `blur` keyframes and changes run on a blur filter the view's layer gets for as long as they run), the settle spring of a `Pager` or horizontal `ScrollView`, and, with `followsAncestorOpacity` (also default false), opacity keyframes and changes.
So `ZStack { Media("diamond") }.keyframes(scale: [1, 1.2, 1], rotation: [0, 12, 0], blur: [0, 4, 0], duration: 0.42)` pulses the hosted view with the drawn siblings; to know when a run ends, set the state that started it back in `after(0.42) { … }`.
Loom copies them (additively, scale pivoting on the ancestor's centre) onto the view's own layer, or onto the scroll container for the scroll view's own and its ancestors' animations, when they start, so hosted content fades, slides and springs with its drawn row, with no per-frame work;
when several ancestors animate opacity at once only the innermost is followed, and a view that is moving on its own frame animation ignores the ancestors' translation and scale while it moves.
Opacity contract: a control with `followsAncestorOpacity` follows every later change too, not only the value at creation:
a plain `.opacity(x)` change on the `Media` or any ancestor sets the view's layer opacity in the same update, and a `withAnimation(d) { … }` change or `.keyframes(opacity:)` runs on the view with the document's curve and duration, so a host never animates the view's alpha itself.
A control with `followsAncestorOpacity` also takes the static `.opacity` of itself and its ancestors (the host view's layer opacity, and the scroll container's for the scroll view and its ancestors), and, inside a scrolled container,
an `"in|out"` transition on it or an ancestor appears the view when the drawn row appears (not for rows realized by scrolling) and fades it out when the row leaves; its moves in a container stay immediate.
Every hosted view, opted in or not, also follows the moves its element and its ancestors make on their own `.animation`: the view is placed at its final frame,
and the move of each animated layer above it (its position, and its size about the layer's anchor; the `Media`'s own layer about its centre, since the view keeps its final size) is copied onto the view's layer as an additive animation with the same curve, duration and start, in the same commit,
so a reaction chip's emoji stays on its pill while the chip slides or grows, and a custom emoji stays in its row through the row's spring.
Nothing is walked until such a move starts. A view that is moving on its own curve, a pressed one and a `LoomHostFramedControl` don't follow.

### Child documents

A screen can place another document as one of its views, with its own runtime, state, handlers, pointer state, clocks, image source, hosted layers and native views:
the host registers it once, `view.childDocuments["wallet.card"] = LoomChildDocument(document: card, trust: .user, context: cardContext, images: stickerFrames, layers: stickerLayers)`, and the document writes `Media("wallet.card", state: ["balance": balance, "title": title]).frame(width: 340, height: 200).id("card")`.
- The child is a `LoomView` the engine creates when the element appears, sizes to the element's frame and removes with it; it moves, clips and follows transitions like any hosted `Media`.
  Without a `.frame` height it is as tall as its document lays out at the given width; it keeps its view and state through theme changes and takes the parent's theme.
- `state:` (the `embedState` property) is a record whose fields are written into the child's state slots of the same names when the view is created and whenever a field changes (one update of the child per change); other child state is the child's own.
- The host reaches the child with `view.childView(id: "card")` (a `LoomView`): `runtime.handle(name, args)` calls its `on` handlers and `runtime.value(of:)` reads its state, synchronously.
- The child runs at the lower of `LoomChildDocument.trust` (default `.user`) and the parent's trust, and sees only the context, libraries, images, media and layers given to `LoomChildDocument`, never the parent's. `configure` runs on each new child view for anything else (a pointer-transform reference, a native-control factory).

### Host switches and control protocols

- **Hosted media.** Hosted `Media` views take the same appear, exit and move from the nearest view at or above them with an `"in|out"` transition: with `Media(m).transition("springGrow|springShrink").animation(duration: 0.2)` the native view springs in, shrinks about its centre and fades before it is removed, and slides to its new frame.
  A media view re-created by a theme or document change doesn't animate.
- **Handing a view to another element.** When the media factory returns a view that an element of the same update already hosts (one renderer view per call endpoint shared by `if paused { Media("v").id("a") } else { Media("v").id("b") }`), the view moves to the new element's frame and stays attached:
  the retired element neither removes it nor runs its exit on it, and the new element doesn't run its appear on it.
- **Host switches for hosted views (opt-in).** `LoomView.nativesFollowPaintOrder` keeps the screen's own hosted views stacked in the document's paint order (keyed siblings that swap places swap their views too, without re-creating them; a new view goes under a later sibling).
  `LoomView.nativeMovesFollowCurve` moves a hosted `Media` view on the curve of its `"in|out"` owner: a spring `animation(mass:stiffness:damping:springDuration:duration:)` becomes Core Animation spring animations on the view's position and bounds; a zero duration and drag-tracking updates move it at once.
  A host that starts a flush with `LoomRuntime.animateNextFlush(_ duration:, curve:)` makes every structural move of that flush (siblings sliding to their new place, hosted `Media` views) use the given `LoomCurve` instead of the default easeOut, stretched to the longest duration requested for that flush.
- **Playback in a window that is not key.** A `LoomNativePlaybackControl` or a playing `LoomHostedLayer` is paused while its window is not the key window (or is occluded).
  One that returns true from `playsInBackgroundWindow` (default false) keeps `setPlayable(true)` while its window is on screen and not occluded even when another window is key (a screen-share picker's live previews while the user clicks the window to share); the viewport scan is unchanged, and the other playback of the view still pauses.
- **Host control protocols.** A host control that conforms to `LoomNativeMotionControl` gets every move as `move(to:curve:)` (the owner's curve, the structural easeOut, or nil for an immediate move) and lays out its own layers on it.
  A host control that conforms to `LoomHostFramedControl` (opt-in per hosted view: the screen's media factory returns such a control for the `Media` names it wants to own) keeps the frame its host gives it: Loom never sets its frame, never animates its appear, move or exit and never masks it to a rounded ancestor, so the host's own frame code and transitions stay as they are.
  Loom still creates it, updates it, stacks it (with `nativesFollowPaintOrder`) and removes it at once with its element, and calls `slotChanged(_ frame:)` with the rect its layout gives the `Media` (after `.padding`, in the `LoomView`'s coordinates, or the scroll document's inside a natively hosted `ScrollView`) when the view is created and whenever that rect changes;
  the default implementation ignores it.
- **Element snapshots for a hosted renderer.** `Media(m).snapshotSource(["amount", "currency"], padding: 2)` hands a host control that conforms to `LoomNativeSnapshotControl` a bitmap of those elements of the same document.
  `snapshotChanged(_ snapshot: LoomElementSnapshot?)` gets one premultiplied sRGB `CGImage` at the backing `scale` with every listed element drawn at its place, and its `rect` (the union of their frames grown by `padding`) in points from the `Media`'s top-left corner.
  Use it where a native renderer refracts, blurs or reflects text the document lays out, instead of shaping the same text again in Swift. The listed stacks are kept as layers.
  The capture runs after an update that changed a listed element (text, colour, frame, a loaded image), and only then; while one of them animates it runs on the frame clock, at most 60 times a second, and stops when they settle.
  An element that is hidden, under `preventsCapture`, or contains the `Media` itself is left out; with nothing left the control gets `nil`. Native views above the document and Metal drawables are not in the bitmap. Controls that don't conform pay nothing.

### Presentation hosts

A host can render one subtree in a view of its own, to move, morph or fade it as a unit (a modal's container over its dim, a row flying to its destination): `LoomView.setPresentationHosts([(element, host)])` with a `LoomPresentationHost` the host creates and places (an empty list ends it).
- **Drawing.** The subtree draws in the host's layer with the element at its origin; the host gives the view its frame, usually `layoutFrame(of: element)` (the element's laid-out frame in the `LoomView`, before any projection) read after each update.
  Hosted views of the subtree (`Media`, fields, glass) become subviews of the host in paint order, and its `aboveNatives()` views draw in the host's foreground plane above them, so a page `Media` can sit between a container's background and its header.
  The foreground plane exists only while the subtree has an `aboveNatives()` part, and a childless `Media` that paints nothing has no layer of its own, so a plain container costs one layer plus its hosted views.
- **Clicks.** Over a painted `aboveNatives()` part of the subtree the click goes to the `LoomView`, which hit-tests the element as usual (keep the host at the element's frame while it takes clicks); elsewhere it reaches the host's hosted views; over the subtree's other layers it falls through to the views below the host.
- **Accessibility.** Hosted views keep their place in the `LoomView`'s accessibility children; the host view itself is not an element.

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

### Particles engine

A particle emitter filling its frame. Arguments are those of `particles(…)`. Core Animation (CAEmitterLayer) by default, on the render server; `Particles("name.sks")` (an Xcode particle file in the host's bundle) or `engine: "spritekit"` runs SpriteKit in a hosted view that pauses when hidden, culled or occluded and is released when it leaves. Give it a `.frame`.
