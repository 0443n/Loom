# Input

Pointer actions and the values they receive, pointer feedback, keys and the order they are routed in, focus, text input, keyboard selection in a list, and drag and drop. Read it when a view reacts to the user.

[Rules](#rules) · [Pointer actions](#pointer-actions) · [Pointer feedback](#pointer-feedback) · [Keys](#keys) · [Focus](#focus) · [Text input](#text-input) · [Keyboard selection in a list](lists.md#keyboard-selection-in-a-list) · [Drag and drop](#drag-and-drop)

## Rules

1. An action modifier runs a block: `.onTap { … }`, `.onDoubleTap`, `.onLongPress`, `.onHover`, `.onDrag`, `.onMagnify`, `.onRotate`, `.onPress`, `.onScroll`, `.onSwipe`, `.onMenu`, `.onLink`, `.onChange`, `.onDrop`. The block can read the values in the table below as plain names.
2. The deepest view with a handler under the pointer gets the event; `.disabled(true)` turns a view's handlers off.
3. Keys go to the focused control first (Space and Return activate it, arrows move a slider), then to a focused text field, then to the document's `on key(name, modifiers)`.
4. `on key` gets a key only while no text field has the keyboard; use `on fieldKey` for keys typed into a field (the app's screens and add-ons).
5. Tab and Shift-Tab move focus through buttons, tappable views, toggles, sliders and text fields in document order; Escape clears focus. A focused button inside nested scroll views is revealed through each scroll view.
6. A text field writes its binding on every edit and runs `.onChange`; Return runs its `.onTap`.
7. Updates during a drag render without animation, so a view follows the pointer; the release update animates with the view's curve.
8. Tests drive taps, menus, keys, focus, typing, scrolling and swipes; they cannot drag, hover or drop. Put the work in a `func` or an `on` handler that a test can call with `handle`.

| Action | Runs | Values |
|---|---|---|
| `onTap` (`action`) | on mouse up, Space or Return when focused | `x`, `y` in the view, `rootX`, `rootY` in the document, when the block reads them |
| `onDoubleTap` | on the second click's mouse up | `x`, `y` in the view |
| `onLongPress` | after a 0.35 s hold without moving | none |
| `onHover` | when the pointer enters and leaves, and on each move when the block reads `x`, `y` | `hovering`, `x`, `y` |
| `onAppear`, `onDisappear` | after the update that creates the view, and after the one that removes it; in a lazy list once per realised key | none |
| `onDrag` | while dragging (after 3 pt) and once on release | `dx`, `dy` since mouse down, `ended`, `x`, `y` of the mouse-down point, `vx`, `vy` velocity, `began` on the first call, `modifiers` held |
| `onPress` | on mouse down (`pressed` true) and on mouse up or cancel (`pressed` false) | `pressed`, `x`, `y` in the view |
| `onScroll` | on every trackpad or wheel scroll event over the view | `dx`, `dy`, `phase`, `momentum`, `x`, `y` in the view, `t`, `precise`, `modifiers` |
| `onMagnify` | on every trackpad pinch event over the view | `magnification` (change since the last event), `ended`, `x`, `y` in the view, `cancelled` |
| `onRotate` | on every trackpad rotation event over the view | `degrees` (change since the last event, counterclockwise positive), `ended`, `x`, `y` in the view, `cancelled` |
| `onSwipe` | at the end of a horizontal trackpad swipe over 50 pt | `direction`: 1 next, -1 previous |
| `onMenu` | on right click, Control-click, VoiceOver "show menu" | `x`, `y` in the view, `rootX`, `rootY` in the document |
| `onLink` | on a click on a `markdown()` link | `url` |
| `onTextAction` | on a host text action range or hotspot, or when a click reveals a spoiler | `phase`, `id`, `payload`, `x`, `y`, `width`, `height` |
| `onChange` | when a control or a written slot changes | `newValue` |
| `onDropHover`, `onDrop` | while a drag hovers, on drop | `hovering`, `kinds`, `files`, `text` |

## Pointer actions

### onTap

`onTap { actions }` (alias `action`)

Runs on mouse up over the view, and on Space or Return while the view has focus. A drag never taps. On a control it runs with the control's own action: `TextField` runs it on Return, and `Toggle(value:)` runs it when it has no `.onChange`.
A block that reads `x`, `y` gets the click point in the view and `rootX`, `rootY` in the document, as in `onMenu` (a name the document defines keeps its meaning); a keyboard or VoiceOver activation and `tap("id")` use the view's centre. Text fields and `Segments` pass their own values and have no pointer position.

### onDoubleTap

`onDoubleTap { actions }`: runs on the mouse up of a double click, with `x`, `y` the click point in the view; `onTap` still runs on each click.

### onLongPress

`onLongPress { actions }`: runs when the view is held for 0.35 s without moving more than 2 pt; the mouse up that follows does not tap.

`onLongPress(delay: seconds) { actions }` (or `.longPressDelay(seconds)` next to it) holds for that view's own delay instead of 0.35 s (`LoomView.longPressDelay`); a shorter click still taps.

`.windowPointerPress()` judges that view's tap and long press by the window's own hit test at release, not by the view's frame: a release over a sheet, a native view or a window above it does nothing, and moving the window cancels the press.

With a `delay:` and an `onDrag` on or around the view, the long press starts that drag: every later move runs `onDrag`, and the release runs it with `ended`:

    Tile(item).onLongPress(delay: 0.25) { lifted = item.id }
        .onDrag { if ended { drop(item.id, dx, dy); lifted = "" } else { liftOffset = [dx, dy] } }

### tapOnPress

`tapOnPress()`: runs `onTap` on mouse down instead of mouse up.

### onHover

`onHover { actions }`: runs with `hovering` true when the pointer enters the view and false when it leaves: `.onHover { playing = hovering }`.
A block that reads `x` or `y` also runs on each pointer move over the view, a press included, with the pointer in the view; leaving passes `hovering` false and the last point: `.onHover { picker.hover(hovering, x, y) }`.

### onAppear, onDisappear

`onAppear { actions }` runs once after the update that creates the view, `onDisappear { actions }` once after the update that removes it. In a lazy list they follow the row key (the `lists` topic): `Tile(it).onAppear { emit("load", it.id) }`.

### onDrag

`onDrag { actions }`

    state pos = 0
    Circle().fill(.accent).frame(width: 40, height: 40).offset(x: pos)
        .onDrag { if ended { withAnimation(0.3) { pos = 0 } } else { pos = dx } }

Runs while the mouse drags over the view, after it moved 3 pt (see `dragThreshold`), with `dx`, `dy` (the translation since mouse down), `ended` (true once, on release) and `x`, `y` (the mouse-down point in the view). Follow the pointer with state the drag writes, and settle on `ended`. A drag never taps.

`modifiers` lists the keys held at that event as in `on key` (`"shift"`, `"cmd"`, `"option"`, `"ctrl"`), so Shift can unlock an aspect ratio. The block also reads `vx`, `vy`: the pointer velocity in points per second, measured over the last 80 ms of moves (the estimate `NSPanGestureRecognizer` gives; `vx` follows the reading direction like `dx`).
A release after the pointer rested for more than 80 ms reports 0. `began` is true on the first call of the drag only, also when that call is the release. Fling on release with the velocity:

    .onDrag { if ended { withAnimation(.spring) { pos = abs(vx) > 600 ? (vx > 0 ? 160 : -160) : 0 } } else { pos = dx } }


In a lazy list the drag and `onPress` follow the row key: if the row is recycled, later moves, the one `ended` and `onPress(false)` reach the view of that key (`dx`, `dy` still from the mouse-down point), or the original view's block if the key is gone.
### dragThreshold

`dragThreshold(points)` on a view with `onDrag` sets how far the mouse must move from the mouse-down point before that drag starts. `dragThreshold(0)` starts it on the first moved point, so a 1 pt or 2 pt move already runs the block, and a release away from the mouse-down point with no drag event runs it once with `ended`; a press released without moving is still a tap.

    state size = 0.5
    Rect().frame(width: 30, height: 240)
        .onDrag { size = max(0, min(1, 1 - (y + dy) / 240)) }
        .dragThreshold(0)

Without the modifier the view uses `LoomView.dragThreshold` (3 pt). The value applies to that drag only: a press on another view keeps its own slop, so a tap that moves 1 pt there still taps when released inside. While a view with `onDrag` is under the mouse-down point, its threshold is also the slop of the taps it covers, as `LoomView.dragThreshold` would be. Negative values count as 0.

### onPress

`onPress { actions }`: runs with `pressed` true when the mouse goes down on the view, and once with `pressed` false when it comes up or the press is cancelled (the view leaves the window, or another press begins).
`x`, `y` are the pointer in the view; a cancelled press reports the last pointer position the view saw.
The false call comes after a drag on the same view, after a long press and after a release outside the view. A Control-click opens the context menu instead of starting a press. If something else swallows the mouse up, the press ends when another press begins or the view leaves the window.
It runs alongside `onTap`, `onDrag` and `onLongPress` on the same view and does not change them. The deepest view with the handler under the pointer gets it, and `disabled` turns it off.
`loomc test` cannot press; put the work in a `func` or an `on` handler that a test can call with `handle`.

### onScroll

`onScroll { actions }`: runs for every trackpad or wheel scroll event over the view and consumes it, so nothing under it scrolls for that event.
`dx`, `dy` are `scrollingDeltaX` and `scrollingDeltaY` of the event: points when `precise` is true (a trackpad), lines for a mouse wheel. `x`, `y` are the pointer in the view, `t` is the event timestamp in seconds and `modifiers` is the list of held keys as in `on key` (`"shift"`, `"cmd"`, `"option"`, `"ctrl"`). `inverted` is true when the deltas are inverted from the device (natural scrolling), so `inverted ? dx : -dx` follows the fingers whatever the setting.
`phase` is "began", "changed", "ended" or "cancelled" for a trackpad gesture and "" for a plain wheel. `momentum` is true for the inertial events that follow a finger lift, and `momentumPhase` is then "began", "changed", "ended" or "cancelled" ("" otherwise), so a view can settle exactly when the inertia stops.
The deepest view with the handler under the pointer at "began" gets the whole gesture and its momentum, even when the pointer leaves it; once such a gesture ends, its momentum events are swallowed until the momentum ends, even if the view is gone. Leaving the window ends a live gesture with phase "cancelled". A plain wheel looks for the view under the pointer on every event.
A gesture that began over no handler is left to the normal scrolling, and so are its momentum events. Documents without `onScroll` behave exactly as before.
`loomc test` cannot scroll this way; put the work in a `func` or an `on` handler that a test can call with `handle`.

### onMagnify, onRotate

`onMagnify { actions }` and `onRotate { actions }`: the deepest view with the handler under the pointer when a trackpad pinch or rotation begins gets every event of that gesture.
While a view's `onDrag` or `onPress` is running, a pinch or rotation anywhere in the window goes to that view's own `onMagnify` or `onRotate`, so a lifted item scales mid-drag.
`onMagnify` runs with `magnification` (the change since the previous event, as `NSEvent.magnification`: scale by `1 + magnification`) and `ended`.
`onRotate` runs with `degrees` (the change since the previous event, counterclockwise positive) and `ended`. `ended` is true on the final event of the gesture.
Both also get `x`, `y`, the pointer in the view, and `cancelled`, true on the last event when the system cancelled the gesture (`ended` is true then too).
Both are opt-in, run alongside an `onDrag` on the same view, never tap, and update without animation like a drag.
`loomc test` cannot send them; put the work in a `func` or an `on` handler that a test can call with `handle`.

### onLook

`onLook { actions }`: mouse look for games (pointer lock). A click on the view locks the pointer: the click also gives the document keyboard focus and the cursor hides and stays where it was.
Every mouse move or drag then runs the block with `dx`, `dy` (points the mouse moved since the last call, positive `dy` is down) and `locked` true, at most once per frame. The locking click runs nothing else; later clicks run `onTap` and `onPress` at the lock point, so a game can shoot.
The block also runs once with `dx`, `dy` 0 and `locked` true when the lock starts, and once with `locked` false when it ends, so a game can pause or show "click to play".
The lock ends on Esc (the document still gets `on key("escape")`), when the document loses keyboard focus, the window stops being key or visible, a sheet, menu or modal opens, the app is deactivated,
on a right click, Control-click or Command shortcut, and when the view or the handler's view leaves the screen or is disabled.
While it is locked, scroll, swipe, pinch and rotation go to the document's `onScroll`, `onSwipe`, `onMagnify` and `onRotate` and never scroll anything else.
A document cannot lock the pointer from a timer, an action or a key: only a click with no modifier on the view, in the key window of the active app, starts it, and a control above the view at the click takes the click instead. The host shows its "Press Esc to exit" notice when the lock starts.
`loomc test` cannot lock the pointer; put the look math in a `func` or an `on` handler that a test can call with `handle`.

### yieldsToControls

`yieldsToControls()` (or `yieldsToControls(cond)`) on a view with `onDrag`, `onPress`, `onMenu`, `onScroll`, `onMagnify` or `onRotate` makes that handler step aside when a control draws above the view at the pointer.
A control is a button, a view with `onTap`, `onLongPress` or `onPress`, a slider, a segmented control, a toggle, a text field or a scroll view or list. A control inside the view does not count.
A drag, press, pinch or rotation that starts over such a control is not armed, so the control tracks it as usual, and a right click or Control-click over it doesn't open the view's `onMenu` (a control with its own `onMenu` opens that one). For `onScroll` only a scroll view or list above the view counts, and the event then scrolls it normally.
"Above" means later in document order; inside a depth-ordered container `zIndex` is honoured, and elements in a `belowNatives()` plane are still compared by document order.
A disabled control without onTap does not count; a disabled view with onTap, a text field, a scroll view or a list still does.
Without the modifier a handler claims the gesture whatever is above it.

### takesFocus

`takesFocus(false)` on a view keeps a click on it from making the `LoomView` the first responder, so a text field being edited elsewhere keeps its focus. A control drawn above the view still takes focus when it is the one clicked.
`takesFocus(true)` is the default. Documents that never use the modifier do no extra work on a click.

### busy

`busy(cond)` marks a control that is waiting for the action it started, such as a write to a server.
While `cond` is true, clicks, Return, Space, VoiceOver presses and custom accessibility actions do nothing on the view and everything inside it, and hover and press effects stay off.
Unlike `disabled`, it doesn't change the look: the control keeps its colours and size, so a spinner inside it can say what is happening.

    Row { RowTitle(text: "Revoke Link"); Spacer(); if revoking { InfiniteProgress(nil, lineWidth: 1.5).frame(width: 16, height: 16) } }
        .onTap { revoke() }
        .busy(revoking)

VoiceOver reads `Loading` after the control's value, announces `Loading` once the wait passes 0.25 s and `Done` when the last busy view in the document ends, unless an alert or sheet took the focus.
A wait shorter than 0.25 s announces nothing. A host sets the spoken words with `LoomView.busyLoadingText` and `LoomView.busyDoneText`, or takes them with `busyAnnouncer`.
Pair it with `exclusive on` (the `state` topic) so the handler itself ignores a second run. Documents that never use the modifier do no extra work.

### focusedField

`focusedField` is the id of the text input that has the keyboard (a `TextField`, `SearchField`, `TokenField` or `CodeField`, or the nearest id above it), or `""` when none has. It is read-only and updates as focus moves, also after `focus("id")` in a test, so a frame drawn around a field can show its focused look: `FieldChrome(focused: focusedField == "search") { SearchField("Search", text: $query, chrome: false).id("search") }`.

### focusable

`focusable(false)` (or `focusable(cond)` with a false value) keeps the view and every control inside it out of the Tab and Shift-Tab order: a tappable swatch, a button, a slider or a text field. The mouse, `onTap`, `onDrag`, VoiceOver actions and `ui.focus(id)` still reach it; only keyboard traversal skips it.

    Rect().fill(color).frame(width: 32, height: 32)
        .onTap { picked = color }
        .focusable(false)

`focusable()` and `focusable(true)` are the default. Documents that never use the modifier walk the Tab order as before.

### onSwipe

`onSwipe { actions }`: a horizontal trackpad swipe over the view runs the block when the gesture ends after more than 50 pt, with `direction` 1 (content moved left, next) or -1. Vertical gestures and mouse wheels scroll as usual.

### onMenu

`onMenu { actions }`: runs on right click, Control-click and VoiceOver "show menu"; the nearest view with one wins, and Control-click never taps. `x`, `y` are the pointer in the view and `rootX`, `rootY` in the whole document, so a menu drawn by the document opens at the pointer (the `overlays` topic). On a `Segments`, `segment` is the index of the segment under the pointer (-1 outside them).
A name the document already defines (a state `x`) keeps its meaning. Tests: `menu("id")` at the centre, `menu("id", x: 30, y: 10)`. In a host, `ui.menu` opens at the click.

### onLink

`onLink { actions }`: runs when a link of a `markdown()` text inside the view is clicked, with `url`: `onLink { emit("link", url) }`. Without one, the document's `on link(url)` handler runs.

### onTextAction

`onTextAction { actions }`: runs for the action ranges and hotspots of host text inside the view (the `hosting-surfaces` topic), with `phase` (`tap`, `menu`, `enter`, `exit`), `id`, `payload` and the action's rect in the text view's coordinates `x`, `y`, `width`, `height`: `onTextAction { if phase == "tap" { emit("open", id, payload) } }`. A click that reveals a spoiler in a `Text` inside the view runs it once with `phase` `reveal`, `id` `spoiler`, a nil `payload` and the text's bounds, so a document can remember the reveal (`state shown = false` … `Span(code).spoiler()` only while `!shown`).

### onScrub

`onScrub { actions }` on a `Slider(lineWidth:)` runs with `phase` (`"start"`, `"move"`, `"end"`, `"hover"`) and `value` while the bar is pressed, dragged or hovered (the `metrics` topic, Slider).

### disabled

`disabled(cond)`: dims a control and turns its handlers off; a disabled `Button` does not hover, press or tap, and tests report it as `element(id).disabled`.

### hitThrough

`hitThrough()` (or `hitThrough(cond)`): clicks over the view reach the native views below a raised overlay (the `hosting` topic); taps, hover and menus of Loom views are not affected.

### blocksPaging, swallowsScroll

`blocksPaging()` (or `blocksPaging(cond)`) on a view drawn over a `Pager`: a horizontal swipe that starts over it
(or over anything inside it) does not page the `Pager` under it, so a tab strip over the pages keeps its own wheel handling.
Put it on the strip itself, not on a wider container, so margins around the strip still page.
The flag counts only when the topmost drawn view under the pointer is the flagged view or inside it;
a drawn decoration above it (even a `hitThrough` one) hides the flag there. Other documents behave as before (`lists`, Pager).

`swallowsScroll()` (or `swallowsScroll(cond)`) on the root view of an overlay that covers other content, such as the `ZStack` of a preview card.
While the topmost drawn view under the pointer is that root or anything inside it, the wheel and trackpad scroll stop there.
Scroll views, `Segments` strips, reveal rows and pagers below do not move.
A sibling drawn over a flagged rect hides it, so flag the root that contains the fill-size content, not one background rect.
The decision is made for each event, not latched for a gesture. A gesture already paging a `Pager` finishes first.

### reveal edge

A row with swipe actions inside a `Pager` blocks the pager's swipe over its whole width, so tabs of rows could not be swiped.
`.reveal(leading: […], trailing: […], edge: 60) { … }` lets the row claim a horizontal swipe only within 60 pt of its leading or trailing side (the `metrics` topic, Swipe action options).
A swipe that starts farther in pages the `Pager`; while a row with `edge` is open the `Pager` waits. `edge` may be state; without it nothing changes. Outside a `Pager` it still limits where a swipe starts the reveal.

## Pointer feedback


### hoverColor, pressColor

`hoverColor(.token)` and `pressColor(.token)` set the background while hovered and while pressed (rows use `.highlight`). A palette-only theme switch refreshes the active fill in place. With `animation(s)`, pointer-driven fill changes animate.

### ripple

`ripple(.token)` grows a circle of that colour from the press point to the farthest corner while the view is pressed (0.65 s, ease-out), clipped to the view's bounds and corners, above its background and below its children; release fades it out in 0.2 s while it keeps growing. A view with a ripple doesn't dim on press. Pair it with `hoverColor` for rows and flat buttons.

### pressOpacity, pressScale

`pressOpacity(x)`: the opacity a pressed view dims to (default 0.6; `1` gives no feedback). `pressScale(s)`: the view springs to scale `s` while pressed instead of dimming (`0.97` shrinks).

### hoverImage, pressImage

`hoverImage("name")` and `pressImage("name")` on an `Image`: the image shown while the enclosing button is hovered or pressed; `hoverTint(.token)` and `pressTint(.token)` tint an image (as a template, like `tint`, replacing the image's own `tint` while the state lasts) or colour a text instead.

### cursor

`cursor("pointingHand")`: the pointer shape over the view: `arrow`, `pointingHand`, `iBeam`, `crosshair`, `openHand`, `closedHand`, `resizeLeftRight`, `resizeUpDown`, `operationNotAllowed`, `dragCopy`, `contextualMenu` and the other `NSCursor` names. The deepest view with a cursor wins.

### tooltip

`tooltip("Full name.pdf")` (alias `help`): the system help tag shown after the hover delay.

### haptic

`import haptic`, then call it from an action. `haptic.tap(kind)` plays one Force Touch trackpad tap: `"generic"` (the default), `"alignment"` (a snap into place) or `"levelChange"` (a step to a new level, the strongest).
`haptic.tap(kind, "drawCompleted")` waits for the window's next display pass, so the tap lands with the frame that shows the change.
`haptic.pattern(steps)` plays a rhythm: strings are taps, numbers are pauses in milliseconds (taps stay at least 20 ms apart), and a new pattern replaces the one playing.

```loom
import haptic
state level = 1
VStack(spacing: 8) {
    Text("Level \(level)")
    Button("Level up") { level += 1; haptic.tap("levelChange") }
    Button("Combo") { haptic.pattern(["generic", 60, "generic", 120, "levelChange"]) }
}
```

A tap is felt only while a finger rests on a Force Touch trackpad and does nothing on a mouse or a Mac without one, so it adds to visible feedback and never replaces it.
Nothing plays while the view is hidden, occluded or minimised or the app is in the background.
Untrusted and user documents (Telegram add-ons) feel it only as the result of a user action: within 2 s of a click, key or command the view handled, so an awaited reply or an `on arrive` right after the click still counts.
They get at most 4 calls per action, 8 taps a second and patterns of 8 taps within 1 s. App documents have no action rule, 30 taps a second and patterns of 16 taps within 2 s.
A host holds a view to the add-on rules with `view.hapticBudget = .plugin`; tests swap `LoomHaptics.performer` for a recording one.

## Keys

### on key

`on key(name, modifiers, repeated) { actions }`

    on key(name, modifiers) {
        if name == "escape" && open { withAnimation(0.2) { open = false } }
        else if name == "down" && contains(modifiers, "shift") { extendTo(sel + 1) }
        else if name == "down" { sel = min(sel + 1, count(rows)) }
    }

- Names: `"left"`, `"right"`, `"up"`, `"down"`, `"escape"`, `"pageUp"`, `"pageDown"`, `"home"`, `"end"`, `"return"`, `"delete"`, `"forwardDelete"` and `"space"`; `modifiers` (optional) is a list of `"shift"`, `"cmd"`, `"option"`, `"ctrl"`.
- `on key(name, modifiers, repeated)`: `repeated` is true for the auto-repeat presses of a held key, so a stepper that moves once per press acts only `if !repeated`.
- The app's screen host adds `"search"` (Cmd+F), `"tab"`, `"cmd0"`…`"cmd9"` (Cmd+0…9), `"cmdR"` (Cmd+R) and `"cmdT"` (Cmd+T). Other keys, letters and shortcuts are the host's.
- **Shortcut keys.** A `LoomView` with both `routesKeys` and `routesShortcutKeys` (every add-on view except overlays) also gives `on key` `"tab"` and the Control and Command letter and digit shortcuts that no menu item took.
- They are named by the lowercase letter or digit with its modifiers: Control+L arrives as `("l", ["ctrl"])`. Option and Shift alone never make a shortcut, so typing is never routed. A key press routed this way counts as a direct user action, as a click does, while its handler runs.
- **Order.** A key goes first to the focused control (Space, Return and Escape on a focused control, Left and Right on a focused slider), then to a focused text field, then to `on key`. `loomc`, the editor and a `LoomView` with `routesKeys` route keys this way; the app's screen host routes them with its own priorities (before `meta done` and before a focused text field).
- **Passing.** In a host the screen takes every key `on key` receives unless the handler calls `ui.pass()`; call it for every key the handler does not act on, so Backspace still edits a field.
- **Tests.** `key("down")`, `key("shift+down")`, `key("shift+tab")` send a key as the user would; after `focus("id")` the focused control gets it first.

### on fieldKey, on paste

`on fieldKey(name, id, send, modifiers)` runs before `on key` while one of the screen's text fields has focus, with the field's `id`, `send` true when Return matches the user's send key, and the `modifiers` list as in `on key`.

`on paste(id, text)` runs on a paste into a field (host only). Each takes the key or paste unless it calls `ui.pass()` (`plugin.passKey()` in an add-on). Tests call them with `handle("fieldKey", args: ["return", "composer", true])`.

In the app's screens the host decides which keys reach it. In a `LoomView` with `routesShortcutKeys` (add-ons) the engine routes the keys typed into the document's own fields: `"up"`, `"down"`, `"tab"` (Shift+Tab has `"shift"` in `modifiers`), `"escape"`, `"pageUp"`, `"pageDown"` and the Control and Command letter and digit shortcuts.

Return still runs the field's `.onTap`, as a direct user action. Characters, editing keys and paste stay with the field, a `.secretField` never routes, and keys typed into another view (the app's composer, another window) never arrive. A command history and Tab completion for a prompt:

    state line = ""
    state history = []
    state back = 0
    TextField("Command", text: $line).id("prompt").onTap { history = history + [line]; back = 0; line = "" }
    on fieldKey(name, id, send, modifiers) {
        if id != "prompt" { plugin.passKey() }
        else if name == "up" && back < count(history) { back += 1; line = history[count(history) - back] }
        else if name == "down" && back > 0 { back -= 1; line = back == 0 ? "" : history[count(history) - back] }
        else if name == "tab" { line = complete(line) }
        else if name == "l" && contains(modifiers, "ctrl") { history = [] }
        else { plugin.passKey() }
    }

While a `.secretField` has the keyboard, `on paste` gets an empty `text`: the host reads the clipboard itself.

### on swipe

Host only. `on swipe(direction)` runs on a three-finger swipe anywhere in the window (`direction` -1 previous, 1 next); two-finger swipes reach `onSwipe` instead.

## Focus

Tab and Shift-Tab move focus through buttons, tappable views, toggles, sliders and enabled text fields in document order, with a focus ring; Space or Return activates the focused control, the arrows move a focused slider, and Escape clears focus. A host can focus a field with `ui.focus(id)`; tests use `focus("id")`.

Inside `ViewThatFits`, Tab and Shift-Tab visit only controls in the chosen alternative.
`focusable(false)` on a view takes it and everything inside it out of that order, as native controls that are not key views are; see `focusable`.
Inside a `Pager`, they visit only the selected page, and changing pages clears focus from a control on the outgoing page.

## Text input

`TextField("placeholder", text: $slot)`, `SearchField`, `TokenField`, `CodeField` (the `controls` topic)

    TextField("Message", text: $draft).lineLimit(5).fillWidth().onTap { sendDraft() }.id("composer")

- Each edit writes the binding and runs `.onChange` with `newValue`; Return runs `.onTap`. A correction written into the slot in `onChange` replaces the field's text with the caret at the end.
- `.lineLimit(n)` with n ≥ 2 wraps and grows the field up to n lines; Shift-Return and Option-Return add a line.
- `.allow("[0-9.,]")` rejects edits that don't match, `.secure()` hides the text, `.limit(n)` caps its length.
- `.secretField("name")` keeps a password or code out of state: no `text:` / `code:` binding, `onChange` gets only `kind` and `length`, `onTap` no arguments, and the host receives the text through `LoomView.bindSecretField` (the `controls` topic).
- Tests type with `type("id", "text")` (appends), and press Return with `focus("id")` then `key("return")`.

## Drag and drop

### dropKinds

`dropKinds("files,image,text")` makes a view with `onDropHover` or `onDrop` a drop destination for those kinds (default all three).

### onDropHover

`onDropHover { actions }`: runs with `hovering` true when a drag that carries an accepted kind enters the view and false when it leaves or drops. Every accepting view under the pointer is targeted, so a screen-wide target and the card under the pointer both react. `kinds` lists what the drag carries; below `app` trust `files` and `text` stay empty until the drop.

### onDrop

`onDrop { actions }`: the innermost accepting view under the pointer takes the drop, with `kinds`, `files` (paths), `text` and `pasteboard` (the drag pasteboard's name, for a library). Native text fields take drags over themselves, unless an accepting view marked `.aboveNatives()` covers them: its frame then takes every drag of the kinds it accepts, the way a screen-wide drop overlay should, and other drags still reach the fields. Put the cards that take the drop inside that view, so hovering a card keeps the overlay targeted.

### Host drop targets

A host that accepts its own pasteboard type (a chat dragged onto a folder tab) sets `LoomView.hostDrop` to a `LoomHostDropTarget` instead of wrapping the view in an `NSView` subclass. The view registers the target's `dropTypes`, hands drags that carry one of them to `update`, `perform` and `exit`, and routes every other drag to the document as before. The view holds the target weakly.
