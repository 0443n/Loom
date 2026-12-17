# Hosting

How a host embeds documents: native views over and under Loom's layers, click routing, the text menu, rendered-text find, pointer lock, hosted media that follows animations, host switches on `LoomView`, the particles engine and layer hosts (`LoomLayerHost`).
Host text, native fonts, hosted glass and glass groups, several ScrollViews in one view, gradient spaces and the other host hooks are in `hosting-surfaces`. Read it when you write the Swift side of a host; a document author needs only the reference topics.

[Native views and click routing](#native-views-and-click-routing) · [Hosted media](#hosted-media) · [Layer hosts](#layer-hosts) · more in `hosting-surfaces`: Host text, Glass, Other host hooks

## Native views and click routing

### aboveNatives details

`aboveNatives()` (or `aboveNatives(cond)`) draws the view and its subtree above every native view of the screen (hosted `Media`, text fields, search fields, native scroll hosts). Without it, Loom layers always draw under native views, so a bottom panel over a hosted native block is hidden.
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
Use it for a backdrop under native video or host-added subviews, which an ordinary first child cannot do because it draws over them.
- **How it draws.** The subtree renders into its own anchor layer inside one `LoomBelowView`, a layer-backed subview created on first use and removed when the last such view leaves. Its layer sits at `LoomView.belowPlaneZ` (-1000), under the document and under any host `zPosition` above that. A document without the modifier creates nothing.
- **Clipping and motion.** The nearest `clip()` ancestor clips it (with its corner radius), as for `aboveNatives()`. Ancestors' opacity, transforms and masks don't apply to it, and its frame follows the view's laid-out frame.
- **Clicks.** The plane never takes a click: a click over it reaches the `LoomView`, so `onTap`, hover and menus of the subtree work as usual, and natives above it keep theirs.
- **Where it is ignored.** Inside a `ScrollView`, `List`, `HList` or lazy container, and inside an `aboveNatives()` or `belowNatives()` ancestor, the view draws in place. A view with both modifiers keeps `aboveNatives()`. Hosted native views inside a `belowNatives()` subtree are not lowered: they stay in the screen's native stack above the plane.
- **Glass.** A `.glass(...)` view in the plane draws its material there, under the natives.

### hitThrough details

`hitThrough()` (or `hitThrough(cond)`) makes the view and everything under it event-less for the click routing of raised and pass-through views: a click over its painted parts reaches the native views below an `aboveNatives()` subtree, and a `passesThroughUnpainted` view lets it through (for example an edge fade drawn over a native list).
Taps, hover and menus of Loom elements are not affected: give the view no handlers.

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
Inside a rounded clipping container (`.cornerRadius(r).clip()`) the view is masked to the container's rounded rect when it reaches a corner, unless the host view has its own layer mask. `.padding` insets the hosted view (and the host's measured width) from the element's frame.
A host control that returns true from `followsAncestorMotion` (default false; every other hosted view is left as it is) follows the animations that its ancestors' layers run while it is placed at the final frame: `x`/`y` and scale keyframes (with their `since:` start), a spring or eased `offset`/`scale` change (not a press scale or a swipe reveal, which have their own handling,
and not a rotation), the settle spring of a `Pager` or horizontal `ScrollView`, and, with `followsAncestorOpacity` (also default false), opacity keyframes and changes.
Loom copies them (additively, scale pivoting on the ancestor's centre) onto the view's own layer, or onto the scroll container for the scroll view's own and its ancestors' animations, when they start, so hosted content fades, slides and springs with its drawn row, with no per-frame work;
when several ancestors animate opacity at once only the innermost is followed, and a view that is moving on its own frame animation ignores the ancestors' translation and scale while it moves.
A control with `followsAncestorOpacity` also takes the static `.opacity` of itself and its ancestors (the host view's layer opacity, and the scroll container's for the scroll view and its ancestors), and, inside a scrolled container,
an `"in|out"` transition on it or an ancestor appears the view when the drawn row appears (not for rows realized by scrolling) and fades it out when the row leaves; its moves in a container stay immediate.
Every hosted view, opted in or not, also follows the moves its element and its ancestors make on their own `.animation`: the view is placed at its final frame,
and the move of each animated layer above it (its position, and its size about the layer's anchor; the `Media`'s own layer about its centre, since the view keeps its final size) is copied onto the view's layer as an additive animation with the same curve, duration and start, in the same commit,
so a reaction chip's emoji stays on its pill while the chip slides or grows, and a custom emoji stays in its row through the row's spring.
Nothing is walked until such a move starts. A view that is moving on its own curve, a pressed one and a `LoomHostFramedControl` don't follow.

### Runtime media data

A host can hand media bytes to a document at run time instead of naming a bundled asset, for example Lottie JSON it downloaded or generated.
- **Registering.** `LoomMediaData.register(json, kind: "lottie", id: "welcome")` (main thread) stores the bytes and returns the source `"lottie:data:welcome"`; a library function returns that string and the document shows it with `Media(source)`.
  Registering the id again replaces the bytes with a new `revision` and calls `update(_:theme:animated:)` on every hosted control showing it, and `update(_:size:scale:space:theme:)` on every `LoomHostedLayer` showing it (in a `LoomView` or a `LoomLayerHost`), so a host that resolves `Media` to a layer needs no view per row; `LoomMediaData.remove(id:)` drops them.
- **Resolving.** The host's media factory resolves the source on the path it already uses for that kind: `LoomMediaSource(element.style.image)` parses `<kind>:<name>` or `<kind>:data:<id>`, and its `payload` returns the registered bytes (only when the kinds match). The engine draws nothing itself; a factory that doesn't know the source leaves the box empty, as for any name.
- **Playback.** Flags after the name, which can follow state like any source: `loop`, `once`, `still`, `paused` (hold the frame), `manual` (no autoplay: wait for a `play=` token), `from=N` and `to=N` (a frame range; `frameRange(count:)` clamps it), `play=<token>` (a new token restarts from `from`), `at=N` (frame triggers: comma-separated or repeated, `frameTriggers` sorted, `frameTriggers(count:)` keeps those inside the animation).
  Other flags (`tint`, host-specific ones) stay in `flags`.
  A hosted control, or a hosted layer that adopts `LoomHostedPlaybackLayer`, is kept when only the flags change (same kind and name or data id, `LoomMediaSource.identity`) and gets `update` with the new source; other hosted layers are re-created for any change of the source string.
  `Media("lottie:data:\(anim):from=0:to=59:play=\(taps)").onChange { if newValue.event == "end" { done = true } }`
- **Events.** A control that adopts `LoomMediaPlaybackControl`, or a hosted layer that adopts `LoomHostedPlaybackLayer`, gets `onPlaybackEvent`; calling it with `LoomMediaPlaybackEvent.ended(frame:)` (`["event": "end", "frame": n]`), `.looped(frame:)`, `.reached(frame:)` (`["event": "frame", "frame": n]`, once per `at=` trigger the player passes) or `.loaded(frames:)` (`["event": "load", "frames": count]`, the animation's frame count once the player has parsed it) runs the element's own `onChange`. Unlike the `changed` callback, a playback event never falls through to an ancestor's `onTap`.

### Host switches and control protocols

- **Hosted media.** Hosted `Media` views take the same appear, exit and move from the nearest view at or above them with an `"in|out"` transition: with `Media(m).transition("springGrow|springShrink").animation(duration: 0.2)` the native view springs in, shrinks about its centre and fades before it is removed, and slides to its new frame.
  A media view re-created by a theme or document change doesn't animate.
- **Host switches for hosted views (opt-in).** `LoomView.nativesFollowPaintOrder` keeps the screen's own hosted views stacked in the document's paint order (keyed siblings that swap places swap their views too, without re-creating them; a new view goes under a later sibling).
  `LoomView.nativeMovesFollowCurve` moves a hosted `Media` view on the curve of its `"in|out"` owner: a spring `animation(mass:stiffness:damping:springDuration:duration:)` becomes Core Animation spring animations on the view's position and bounds; a zero duration and drag-tracking updates move it at once.
  A host that starts a flush with `LoomRuntime.animateNextFlush(_ duration:, curve:)` makes every structural move of that flush (siblings sliding to their new place, hosted `Media` views) use the given `LoomCurve` instead of the default easeOut, stretched to the longest duration requested for that flush.
- **Host control protocols.** A host control that conforms to `LoomNativeMotionControl` gets every move as `move(to:curve:)` (the owner's curve, the structural easeOut, or nil for an immediate move) and lays out its own layers on it.
  A host control that conforms to `LoomHostFramedControl` (opt-in per hosted view: the screen's media factory returns such a control for the `Media` names it wants to own) keeps the frame its host gives it: Loom never sets its frame, never animates its appear, move or exit and never masks it to a rounded ancestor, so the host's own frame code and transitions stay as they are.
  Loom still creates it, updates it, stacks it (with `nativesFollowPaintOrder`) and removes it at once with its element, and calls `slotChanged(_ frame:)` with the rect its layout gives the `Media` (after `.padding`, in the `LoomView`'s coordinates, or the scroll document's inside a natively hosted `ScrollView`) when the view is created and whenever that rect changes;
  the default implementation ignores it.
- **Visible rect.** `LoomView.onVisibleRectChange = { rect in … }` reports the view's `visibleRect` whenever it changes while the view is in a window: live and programmatic scrolls of every enclosing `NSClipView` (bounds), frame changes of the view and every ancestor (a row moving inside its table), deduplicated, and once when set or attached. A host that culls content to what is on screen uses it instead of observing `NSClipView` notifications itself; nil stops observing, and leaving the window stops reports.

### Presentation hosts

A host can render one subtree in a view of its own, to move, morph or fade it as a unit (a modal's container over its dim, a row flying to its destination): `LoomView.setPresentationHosts([(element, host)])` with a `LoomPresentationHost` the host creates and places (an empty list ends it).
- **Drawing.** The subtree draws in the host's layer with the element at its origin; the host gives the view its frame, usually `layoutFrame(of: element)` (the element's laid-out frame in the `LoomView`, before any projection) read after each update.
  Hosted views of the subtree (`Media`, fields, glass) become subviews of the host in paint order, and its `aboveNatives()` views draw in the host's foreground plane above them, so a page `Media` can sit between a container's background and its header.
  The foreground plane exists only while the subtree has an `aboveNatives()` part, and a childless `Media` that paints nothing has no layer of its own, so a plain container costs one layer plus its hosted views.
- **Clicks.** Over a painted `aboveNatives()` part of the subtree the click goes to the `LoomView`, which hit-tests the element as usual (keep the host at the element's frame while it takes clicks); elsewhere it reaches the host's hosted views; over the subtree's other layers it falls through to the views below the host.
- **Accessibility.** Hosted views keep their place in the `LoomView`'s accessibility children; the host view itself is not an element.

### Particles engine

A particle emitter filling its frame. Arguments are those of `particles(…)`. Core Animation (CAEmitterLayer) by default, on the render server; `Particles("name.sks")` (an Xcode particle file in the host's bundle) or `engine: "spritekit"` runs SpriteKit in a hosted view that pauses when hidden, culled or occluded and is released when it leaves. Give it a `.frame`.
- **Colour over life on Core Animation.** `colors: […]` with `times: […]` keyframes every particle's colour over its life (`colors: ["#FFFFFF00", "#FFFFFF94", "#FFFFFF00"]` fades each speck in to 0.58 and out again).
  `times` are fractions of the life, one per colour, rising and clamped to 0…1; without them, or with another count, the colours are evenly spaced. Each channel is linear between keyframes and holds before the first and after the last.
  The keyframes run on the render server through the emitter's per-life value behaviours, replace the cell's `color` (set to the first keyframe), `colorRange`, `alphaRange` and `alphaSpeed`, and apply to every cell of the emitter (give the top-level `colors:`, not a `cells` record's).
  A fully transparent keyframe takes its nearest visible neighbour's RGB, so a fade to clear changes alpha only. Where the system has no emitter behaviours the cells fall back to a linear ramp to the last colour from the most opaque one (or the first, when the last is the most opaque).

## Layer hosts

`LoomLayerHost` renders a document into a plain `CALayer` instead of an `NSView`, for components that callers embed as sublayers (a status badge, an inline emoji, a shimmer).
It drives the same pipeline as `LoomView` (runtime, layout engine, text system and renderer), so state, `on` handlers, `emit`, transitions and `.animation`, shimmer and other Core Animation effects, hosted layers and theme recolouring behave the same.
```swift
let host = LoomLayerHost(document: document, theme: theme, size: CGSize(width: 20, height: 20), layers: makeStatusLayer, trust: .app)
parent.addSublayer(host.layer)
host.set("emoji", .string(id))
host.onEmit = { name, args in … }
```
- **Lifetime.** `layer` holds its host weakly: keep the `LoomLayerHost` alive as long as its layer is shown. The host's root layer has `anchorPoint` zero; place it with `position` or `frame`.
- **Init.** `init(document:theme:environment:initialState:size:libraries:images:layers:trust:scale:startsSources:rendersInitially:hostTextRegistry:)`, or `init(document:context:…)` with a `LoomUIContext`. `scale` defaults to the main screen's;
  set `host.scale` when the layer moves to another backing scale. With `rendersInitially: false` nothing renders, not even after setting `size`, `theme` or state, until `updateNow()`.
- **State and actions.** `set(_:_:)`, `publish(_:_:)` (any thread), `value(of:)`, `handle(_:_:)` runs an `on` handler, `onEmit` receives events the document doesn't handle.
  Changes render on the next main-queue turn, or at once with `updateNow()`; `hasPendingUpdate` tells whether one is waiting. `onUpdate` runs after each pass.
- **Sizing.** The document fills `layer.bounds`: set `host.size`, or the layer's `bounds`/`frame` (the host re-lays out in the layer's `layoutSublayers`). `intrinsicSize` is the document's natural size (measured with an unbounded proposal, or `fittingWidth` wide) after each pass, and `onIntrinsicSizeChange` reports changes.
  With `sizesToFit` the host sets `layer.bounds` to that size itself. `fittingSize(for:)` measures any proposal.
- **Theme.** `theme` recolours in place when only colours change and re-renders otherwise. `backgroundToken` (default none) paints the root with a theme colour; the layer is transparent by default.
- **Hosted layers.** `Media` elements get `LoomHostedLayer`s from `layers:`/`hostedLayers`, as in a `LoomView`. Players stay paused until the owner sets `playsMedia = true` (for example while the owner's view is in a visible window) and pause again when it is set back.
  A hosted layer or inline emoji media gets `hosted(in: nil)` because a layer host has no view; set `mediaVisibilityView` to the view that shows the host's layer (a row or cell view) and every hosted layer and inline media gets `hosted(in: thatView)`, now and when created later, so players that track window visibility through a view keep playing. Setting it back to nil hands them nil again.
- **Clicks.** The host takes no events. An owner that wants clicks forwards them in the layer's coordinates: `takesClick(at:)` tells whether an element with `.onTap` (or a bound `Toggle`) is under the point, `click(at:)` runs it (with `tapPoint` arguments),
  and `element(at:where:)`, `element(id:)` and `frame(of:)` find elements and their frames.
- **Not supported.** Pointer, keyboard, focus, hover, press states, scrolling input, text selection, accessibility, native controls and native `Media` views (`media:` factories),
  glass, shaders, charts' frame-driven animations, the fire timer, lazy lists (lists are built eagerly) and hosted players that wait for a visible ancestor (`playbackVisibleAncestorID`). Use a `LoomView` for those.
