---
name: lcars-overlay-windows
description: Use when adding or changing anything clickable, typeable or flyout-style on the Ready Room desktop panel, such as a new section that takes clicks, an LCARS panel that grows out of the column, its shading or animation, or offline renders of it. Also use when an overlay crops its shadow, misses clicks, shows a faint tint, floats wrongly, or loses text focus.
---

# LCARS overlay windows (Ready Room)

The panel is a click-through window on the desktop. Everything you can click is a separate small window laid exactly over a gap the panel leaves for it. Everything that grows out of the column is drawn inside one transparent, borderless window. These are the decisions behind that, and the traps each one avoids. The TASKS feature is the reference implementation: `Sources/TodoSection.swift`, `TodoFlyout.swift`, `TodoFlyoutViews.swift`.

## Windows and levels

| Window | Level | Clicks | Made by |
|---|---|---|---|
| Panel (`main.swift`) | `desktopWindow + 1` | `ignoresMouseEvents = true` | `makeWindow` |
| Clickable slot (audio buttons, TASKS rows) | `desktopOverlayLevel` (`desktopIconWindow + 1`) | yes, first click lands | `makeDesktopOverlayPanel` |
| Flyout | `desktopOverlayLevel`, `.floating` while focused (COMMS also while live, unfocused) | yes, and keyboard | `FlyoutPanel` (`canBecomeKey`) in `FlyoutWindow` |

- **Slot pattern.** The panel draws an empty, correctly sized gap and reports its frame with a `PreferenceKey` in `RootView.space` (`TodoSlotFrame`, `AudioControlsFrame`). The model stores it, and a window object converts it to screen coordinates: panel space is top-down and the screen is bottom-up, so `y = host.maxY - (slot.minY + height) * scale`. Every size is multiplied by `cfg.scale`, and the SwiftUI content uses `.scaleEffect(s, anchor: .topLeading)`.
- **Section with no gap.** If the panel already draws the section (ATMOS, say) and you only want it clickable, the slot window holds just a `clickCatcher` the size of the section, with no visible content. Redrawing the text there doubles it and its shadow. Report the frame from a `GeometryReader` background on the section and re-place the window on every change, because sections change height with content, alerts and loading.
- **Above the desktop icons.** Below `desktopIconWindow + 1`, Finder's desktop takes the clicks. Never put an overlay above `.floating`.
- **First click.** Host content in `FirstClickHostingView`, so one click both activates and acts.
- **Slot windows don't activate; the flyout does.** `makeDesktopOverlayPanel` is `.nonactivatingPanel`, so clicking a row never pulls focus from the user's app. The flyout is a plain `.borderless` `NSPanel` subclass with `canBecomeKey` true, because it has to take the keyboard.
- **Float while focused.** The flyout goes `.floating` only when `NSApp.isActive && panel.isKeyWindow`. Re-check on `didBecomeActive` / `didResignActive` and on key changes. macOS can refuse activation, and then the flyout must stay on the desktop rather than float without the keyboard. Opening it calls `NSApp.activate()` and then `panel.makeKey()`.
- **The exception: a flyout that never takes the keyboard.** COMMS opens from a global hotkey and must not pull focus from the app you're in, so at desktop level it would open behind that app. It sets `FlyoutWindow.floatsUnfocused` while it's open (`CommsModel.floatsAboveApps`), except when pinned and idle, where it goes back to the desktop like TASKS. A flyout keeps its level while it shrinks away, so the close animation isn't hidden. The COMMS side panel (`CommsSidePanelWindow.floatsUnfocused`) has its own rule, `CommsSidePanelFloat`, because it stays out until put away: it floats while she's live, and for `dax.autoCloseSeconds` after her turn ends (done, denied or faulted) or after it opens while she's idle, then drops to the desktop (never closing windows). Hidden, it never floats. Don't use this for a flyout you type in.
- **Multiple pop-outs open at once (no auto-close).** Opening one pop-out never closes another, and COMMS flyouts never auto-close. `PopoutCoordinator` (`Sources/PopoutCoordinator.swift`) lays out all open pop-outs across the middle strip between the left column and the COMMS side panel via the pure `PopoutLayout.solve` 2D lane packer (`Sources/PopoutLayout.swift`). Pop-outs shrink vertically and horizontally toward their minimums before opening an outer lane, keep their lane while open, and slide inward when a neighbor closes. If truly no space remains, existing pop-outs stay untouched and the clicked trigger flashes red (`alert`).
- **Option B3 hybrid connectors.** Unobstructed pop-outs aligned with their source draw a continuous `full(length:)` bridge (`TodoArm.make`), spanning across cleared corridors if needed. Outer-lane or vertically shifted pop-outs whose straight corridor is blocked use `stubAndCap`: a `14pt` half-round cap on the pop-out plus a `14pt` half-round stub on the source button/edge.
- **Reuse, don't fork.** `clickCatcher`, `Raised`, `Reveal`, `.paintIn`, `TodoArm` and `TodoPanelFrame` (in `TodoFlyoutFrame.swift`) aren't task-specific; use them as they are. `FlyoutWindow` shares window setup (`makeFlyoutPanel`), glass underlays, and level rules (`OverlayLevel.decide`), while `PopoutCoordinator` owns multi-window placement. Keep `clickCatcher` strictly inside each panel's frame so clear pixels between non-overlapping pop-outs pass clicks through.

## Clicks through transparent pixels

The window server passes clicks through fully transparent pixels, so a hollow (outline theme) or empty area never gets them.

- Put one `clickCatcher` (`Color.black.opacity(0.012)`) behind each clickable area, and nothing more. Several stacked catchers add up to a visible tint, and the user will see "an overlay behind the tasks".
- Apply it **outside** any shadow modifier (`.background(clickCatcher)` after `.modifier(Halo())`). Inside, it casts a faint shadow rectangle.

## Drawing so it matches the panel

- **Backgrounds are transparent.** The flyout is an LCARS frame (rail, elbow, top and bottom bars, close cap) with nothing behind its content except the optional `cfg.backdropOpacity` / `backdropBlur` glass, the same as the panel.
- **Two shadows, two jobs.** `Halo` is the text shadow, for legibility on any wallpaper. `Raised` is the drop shadow that lifts frame pieces off the desktop. Panel text gets `Halo`, and frame shapes and connector bars get `Raised`.
- **One shell, one shadow.** Draw the rail, elbow, bars and connector together, then `.compositingGroup().modifier(Raised())`. Pieces shaded one by one show seams and double-dark overlaps where they meet, which the user flags as "overlaps should be clean and smooth".
- **Elbows are one path.** A frame's rail, elbow, arm and inner corner are one `LElbowView` (`LCARSElbow.railPath`), mirrored for a right rail, so the shell casts one shadow and the outline theme strokes it once. See `docs/design/lcars-r2.md`.
- **The connector is part of the frame.** The bar from the column is a `TodoArm` (`y`, `length`, `detachedCap`) constructed with `TodoArm.make(connector:anchorY:panelMinY:scale:)` so `TodoPanelFrame`, `TerminalPanelFrame`, `DebriefShell`, and `DaxPanelPopout` draw either a continuous bridge or a `14pt` half-round outer cap (`LSegmentShape`) inside the composited `.compositingGroup().modifier(Raised())` shadow.
- **Leave room for shadows.** Anything clipped at a window edge or a mask edge cuts its shadow off hard. Pad slot windows by `TodoMetrics.shadowRoom` (8) on every side except where a `.full` flyout joins, and pad `Debrief`/`DaxPanel` coordinator windows with `DebriefMetrics.popoutWindowFrame(for:scale:)` (`Reveal.margin` on open sides, plus cap shadow room when `.stubAndCap`). Grow-in masks extend `Reveal.margin` (14) past the content on all open edges.

## Animation: one big window, masks inside it

The flyout window covers everything from the column's right edge to the screen's `visibleFrame.maxX`, at full height, and stays that size. Panels are positioned and revealed inside it with SwiftUI masks and offsets. Resizing an `NSWindow` every frame stutters, and a window cut to the panel's size crops the shadow. The sequence is the bar first (`barDuration` 0.12), then the panel growing from the bar (`growDuration` 0.3), then the content fading in. Closing reverses it.

## State and focus traps

- **Combine on `@Published` fires before the value is stored.** In a sink, use the value handed over (not `self.x`), and hop with `DispatchQueue.main.async` before reading other state.
- **SwiftUI macros are banned.** CI greps `Sources` for `@(State|Observable|Bindable|Entry|FocusState)\b|#Preview`, and comments count. Use `ObservableObject` + `@Published`, and set focus through AppKit: walk to the `NSTextField` and `makeFirstResponder` it.
- **A focused field keeps its old text.** Before swapping what a text field edits, call `window.makeFirstResponder(nil)`, and give the editing view `.id(ObjectIdentifier(editor))` so it's rebuilt.
- **Esc** comes in as `cancelOperation` on the panel subclass.

## Seeing it without the screen

Sessions usually have no Screen Recording or Accessibility permission, so `screencapture` and clicking aren't available. Josh checks on screen. You check offline:

- Render the real views with demo data, as `tools/promo/main.swift` does: build every source except `main.swift` plus your renderer, then Read the PNG.
- Use `NSHostingView` in an offscreen window with `cacheDisplay(in:to:)`, not `ImageRenderer`, whenever text fields, text editors or date pickers are in view. `ImageRenderer` draws AppKit-backed controls as yellow "prohibited" boxes.
- Lay the slot windows' content over the panel with `.overlayPreferenceValue(<SlotKey>.self, alignment: .topLeading)`. Wrap the overlay's children in `ZStack(alignment: .topLeading) { Color.clear; ... }`, or they stack instead of sitting at their offsets.
- **Never let a render touch real user files.** A `TodoStore` on `.standard` saves to `~/.config/ready-room/tasks.json` on a debounce timer, and spinning the run loop fires it. Use `Model(todoFile:)` with a scratch file. Never call `model.start()`, which taps Spotify's audio and asks for calendar access. For the spectrum, use `spectrum.showStill(_:)`.
- Give the panel enough height: 870 pt fits every section with a short agenda, and 1240 shows a full week. Shorter, and AGENDA collapses and slot frames land on top of other sections.
- Pure geometry (where a panel goes, clamping to the screen) belongs in a Foundation-only file tested by `tests/run.sh`, like `TodoGeometry`. `tests/run.sh` lists its source files by name, so add the new file there.

## Checklist for a new clickable or grow-out feature

1. Gap in the panel, plus a `PreferenceKey` for its frame in `RootView.space`.
2. A `makeDesktopOverlayPanel` window placed from that frame (scaled, flipped, with shadow room), hidden when the section is.
3. Flyout content inside the existing big-window approach: one composited shell with an arm, `Raised` on the frame, `Halo` on text, one `clickCatcher`.
4. Float-while-focused levels, Esc, AppKit focus, `makeFirstResponder(nil)` before swaps.
5. Unit tests for any geometry or data logic in `tests/run.sh`, plus an offline render you've looked at.
6. Then `./install.sh </dev/null` and ask Josh to check it on screen: shadows, overlaps, clicks with another app in front, and typing. Until he has, report those as unchecked.
