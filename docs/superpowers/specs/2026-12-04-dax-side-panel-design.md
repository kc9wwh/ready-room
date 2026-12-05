# COMMS side panel and voice visualizers — design

Date: 2026-12-04 · Status: awaiting approval · Part of #4

Mockups: the "Dax" design canvas, https://claude.ai/artifact/KujriYjkoGj13iBMM3HJu3 (boards **Side panel**, **Modes**, **Menu**, and the four visualizers **A–D**). The numbers below are taken from it, so the canvas is a reference, not a requirement to open.

## Intent

COMMS phase 1 gives Dax a small flyout that grows out of the COMMS row while she listens, works and talks, then goes away. That suits a quick question. For longer stretches of work, Josh wants Dax to have **her own LCARS column on the right side of the screen**: a big voice visualizer, the things he's asked her to do and where each stands, and the conversation. He wants **both**, and to choose between them: the simple flyout for light use, or the dedicated side panel, opened from the COMMS row on the left and easy to put away when he's not using it. It should open and close with an LCARS animation.

He looked at four visualizer styles, picked **A · Sensor ring**, then asked for **all four to be selectable from the menu bar**, with the ring as the default. He doesn't want segmented bars on the dedicated panel.

## Goals

- A setting, `dax.display`, with two values: `flyout` (today's behaviour) or `panel` (the side panel). Both are reachable from the menu bar and from a button in each surface.
- In `panel` mode, the COMMS row on the left opens and hides a right-edge LCARS side panel. The panel has five sections: header, VOICE, MISSIONS, LOG and SYS.
- It opens and closes with a staged LCARS reveal: the sections clip in from the right one after another, and close in reverse.
- Four voice visualizers (ring, bloom, ripple field and signal trace) are chosen with `dax.visualizer` and a **Visualizer ›** submenu, defaulting to the ring.
- The chosen visualizer can also replace the segmented bars in the flyout's strip, at mini size.
- The side panel can do everything the flyout can: talk, approve or deny a tool, read the conversation, start a new one.

## Non-goals

- No new speech behaviour. Sentence streaming, barge-in and tool status lines are phase 2 of #4. The panel shows a tool line only once phase 2 provides one.
- No background or parallel work. That's away missions, phase 3 of #4: background `claude -p` sessions tracked in `missions.json`, shown in a MISSIONS strip under TASKS. This design doesn't build them.
- Nothing is kept across launches beyond the config. The conversation is still in memory only, as in phase 1.
- The panel can't be resized or moved, and there's no choice of screen. It goes on the screen the column is on.
- No per-visualizer settings beyond the choice of visualizer.

## Anti-goals (a failure even if it works)

- Opening the panel takes the keyboard. The hotkey must never pull focus from the app in front. The panel takes the keyboard only when clicked, as the flyout does today.
- Putting it away takes more than one action, or leaves something behind on the right edge. When hidden, its window is ordered out, so desktop icons on the right edge can be clicked again.
- It costs noticeable CPU while idle. A hidden panel draws nothing, and an open panel in STANDBY doesn't animate.
- It looks like a normal macOS window, with a title bar, system chrome or a window shadow.
- It blocks clicks outside what it draws.
- Segmented bars on the dedicated panel.
- The build needs Xcode, third-party code, or SwiftUI macros. `install.sh` and CI build with the command-line tools only, and CI rejects `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState` and `#Preview`.

## Constraints from the existing code

- Overlay windows follow `.claude/skills/lcars-overlay-windows/SKILL.md`:
  - borderless non-activating panels at `desktopOverlayLevel`, using `FirstClickHostingView`;
  - float only while focused;
  - one big window with masks inside it, rather than animating the window;
  - render offline to check.
- `FlyoutWindow` ([Sources/Flyout.swift](../../../Sources/Flyout.swift)) owns the float-while-focused rule and the one-flyout-at-a-time rule. The side panel needs the first rule but not the second (see "The side panel window").
- `CommsModel.isOpen` says whether Dax's surface should be out. Today `CommsFlyoutWindow` follows it. `togglePanel()`, `hide()`, `close()`, `pinned` and auto-close already define the flyout's lifecycle.
- The voice spectrum arrives as `SpectrumFrame` (`levels` and `peaks`: 28 log-spaced bands, 50 Hz–16 kHz, each 0–1) at 30 fps, through COMMS's own `SpectrumMonitor` (`CommsController.spectrum`). While listening there's only `CommsModel.level`, a single 0–1 mic level.
- **Menu.** The menu is rebuilt in `menuNeedsUpdate` (main.swift). The Theme submenu uses checkmarks, and `AppConfig.setTheme` edits config.json in place, keeping the user's formatting, then calls `model.tick()` so the change shows at once.
- **COMMS state colours** (`commsHex`):

  | State | Colour role |
  |---|---|
  | standby | `railCore` |
  | listening | `accent` |
  | transcribing, working | `pillNext` |
  | speaking | `info` |
  | approval | `warn` |
  | error | `alert` |

- **Tests.** `tests/run.sh` compiles chosen sources with the test files into one executable.

## Approaches considered

**Where Dax's dedicated surface lives**

1. **A separate right-edge window**: *chosen.* It's a slot-style overlay window of its own, drawn like the column and following the same window rules. It doesn't crowd the column, it can be hidden completely, and it reuses the overlay pieces that already exist.
2. **Grow the left column**: rejected. The column has a fixed width and is already full (clock, agenda, tasks, audio). A big visualizer and a mission list would push the calendar out.
3. **A normal app window**: rejected. It would have a title bar and chrome and take focus, which are both anti-goals.

**Flyout, panel, or both**

Josh decided on **both, chosen by setting**. The flyout stays as built in phase 1, for light use; the panel is for heavier use.

**Visualizer**

Josh reviewed four styles, picked A (Sensor ring), then asked for all four to be selectable from the menu bar, with A as the default.

**How the visualizers are drawn**

1. **SwiftUI `Canvas`**: *Claude's call.* It's what `SpectrumBars` already uses. It needs no new framework, its `addFilter(.shadow…)` gives the glow, and about 1,000 strokes at 30 fps is well within it.
2. **Metal**: rejected. Shaders are awkward in a single `swiftc` build with no Xcode, and Metal is far more than four 2D line drawings need.
3. **CAShapeLayer trees**: rejected. They need more AppKit plumbing and gain nothing over Canvas.

## Design

### Config

Three new optional keys in the `dax` block, parsed in `DaxConfig`:

| Key | Values | Default | What it does |
|---|---|---|---|
| `display` | `"flyout"`, `"panel"` | `"flyout"` | Where Dax appears. |
| `visualizer` | `"ring"`, `"bloom"`, `"mesh"`, `"scope"` | `"ring"` | The voice visualizer. |
| `visualizerInFlyout` | `true`, `false` | `true` | Whether the flyout's strip uses the visualizer, at mini size, instead of the segmented bars. |

- Unknown values fall back to the default.
- `display` defaults to `flyout` so phase 1 users see no change. *(Claude's call.)*
- Document the keys in the README's `dax` table and in `config.example.json`.

### Menu bar

These items show only when COMMS is enabled, after **New Conversation**:

```
Talk to Dax  (hold ⌃⌥D)
New Conversation
Dax Appears In      ›   ✓ Flyout
                          Side Panel
Visualizer          ›   ✓ Sensor Ring
                          Bloom
                          Ripple Field
                          Signal Trace
                          ─────────────
                          ✓ Show in Flyout Too
```

- The "Dax" in the titles comes from `dax.name`, as **Talk to Dax** does now.
- Choosing an item writes the key into the `dax` block of config.json in place and keeps the user's formatting, as `setTheme` does. Then it calls `model.tick()` so the change applies at once.
- The menu shows only when `dax.enabled` is true in the file, so the `dax` block always exists. Within it, replace the key if it's there and insert it if not.

### Switching between flyout and panel

There are three ways to switch, and all of them write `dax.display`:

- the menu;
- **DOCK ▸** in the flyout;
- **◂ POP OUT** in the panel.

If Dax's surface is out when the setting changes:

- the old surface closes and the new one opens;
- a turn in progress carries on;
- switching to the flyout starts its usual auto-close.

The other surface never opens while one mode is set.

### The side panel window

- **Size and position.** It's a borderless `NSPanel` on the column's screen. It's 390 pt wide at scale 1, placed 14 pt from the right of the screen's `visibleFrame`, 6 pt from the top and 14 pt from the bottom. All of these are multiplied by `cfg.scale`. The window is exactly that rect and never animates; the reveal is done with masks inside it.
- **Drawing.** It's drawn the way the column is: directly on the desktop, with no backdrop or window shadow, text with `Halo`, and the outline theme stroked.
- **Clicks.** Transparent pixels pass clicks through; hit areas use the near-invisible backing the skill describes.
- **Level.** It sits at `desktopOverlayLevel` while unfocused and floats while it has the keyboard, the same rule as `FlyoutWindow`. Pull that rule out into something both can use, or compose a `FlyoutPanel`; that's the builder's call. Because it never takes the keyboard when it opens, it also floats without it while she's live (listening, transcribing, working, speaking or awaiting approval), and for `dax.autoCloseSeconds` after her turn ends (standby, needs approval or a fault) or after it opens while she's idle, then drops to `desktopOverlayLevel`; 0 means no linger, and a hidden panel never floats. *(Claude's call, after phase 1's 878f6ec)*
- **Focus.** It never takes the keyboard when it opens, only when clicked.
- **Other flyouts.** It is **not** part of the one-flyout-at-a-time rule. Opening TASKS doesn't hide it, and it doesn't close TASKS. It's a dedicated column, and TASKS panels grow from the left column, so they rarely reach the right edge. Where they do overlap, whichever has focus floats. *(Claude's call.)*
- **Hidden.** Its window is ordered out.

**Lifecycle in panel mode.** The panel is the dedicated option, so it stays out until put away. *(Claude's call.)*

- **Opens on:** the hotkey or TALK, the COMMS row's status line, or **Talk to Dax**.
- **Hides on:** **HIDE ✕** in its header, the COMMS row's status line, or Esc while it has the keyboard. A turn in progress carries on when it hides.
- **No auto-close.** `autoCloseSeconds` and PIN don't apply in panel mode.
- **At launch:** it starts hidden.
- **Ending a turn** without hiding: an **END** pill shows in VOICE while a turn is under way, listening included. It does what the flyout's close cap does to the turn (stops the mic, Claude and her voice, and denies anything waiting), but leaves the panel open.

**The LCARS reveal.**

- **Open:** each of the five sections is masked from `inset(0 0 0 100%)` to fully shown, so it paints in from its right edge. Section *i* starts at *i* × 90 ms and takes 280 ms, easing out.
- **Close:** the same in reverse. Section *i* starts at (4 − *i*) × 50 ms and takes 200 ms, easing in. Then the window is ordered out.
- **Interruptions:** reopening during a close reverses from where it is.

### Side panel layout

The panel mirrors the left column, as in the mockups. Its LCARS rail (64 pt at scale 1) runs down the **right** side, the screen-edge side. It carries each section's label, with the elbows at top right and bottom right. Content sits to the left of the rail, and title bars run leftward from it. The column's frame pieces only draw a left rail, so this needs mirrored versions. *(Answered by the mockups Josh reviewed.)*

From top to bottom, at scale 1:

```
╭────────────────────────────────────╮
│ HIDE ✕  ◂ POP OUT    COMMS · DAX ▐▐│  header      rail: railTop
│ DAX            [SPEAKING]  ⌃⌥D   ▐▐│
│ SINCE 08:14 · 6 EXCHANGES        ▐▐│
├────────────────────────────────────┤
│            ╭──────╮        VOICE ▐▐│  VOICE       rail: state colour
│           (  RING  )             ▐▐│
│            ╰──────╯              ▐▐│
│  reply caption / approval line   ▐▐│
│  [TALK] [MUTE] [NEW CONVO] [END] ▐▐│
├────────────────────────────────────┤
│ 1 ACTIVE · 3 FINISHED   MISSIONS ▐▐│  MISSIONS    rail: railCore
│ ACT  summarize #help-customers   ▐▐│
│ WAIT post the recap APPROVE DENY ▐▐│
│ DONE check CI                    ▐▐│
├────────────────────────────────────┤
│ (exchanges, newest at bottom) LOG▐▐│  LOG         rail: railAtmos
├────────────────────────────────────┤
│ MLX-AUDIO ONLINE             SYS ▐▐│  SYS         bottom elbow and stardate bar
╰────────────────────────────────────╯
```

The reveal paints each section in from its right edge, so the rail comes in first and the content follows it leftward.

**Header.**

- The title bar reads `COMMS · <NAME>`, with **HIDE ✕** on the right.
- Below it:
  - her name, large;
  - a state pill showing `CommsState.label`, in the state colour;
  - the hotkey hint;
  - a line `SINCE hh:mm · N EXCHANGES`, from this run's first exchange.
- **HIDE ✕** and **◂ POP OUT** sit at the left end of the title bar, as in the mockups.

**VOICE.**

- The visualizer, centred, at these sizes:

  | Visualizer | Size | Shape |
  |---|---|---|
  | ring, bloom | 260 × 260 | square |
  | mesh | 306 × 204 | wide |
  | scope | 306 × 170 | wide |

- Below it, one or two lines:
  - while speaking, the start of her reply;
  - while working, `WORKING · 0:12`, plus phase 2's tool line once it exists;
  - when awaiting approval, `<NAME> WANTS TO USE` and the tool, with **APPROVE** and **DENY**: the same as `CommsStrip`'s approval case, and the same model calls;
  - when tools were denied, `NEEDS APPROVAL` and the denials, as in the strip;
  - on error, the fault and its fix;
  - in standby, any standby note (for example MLX-AUDIO OFFLINE and its fix).
- Then the buttons:
  - **TALK**: the same toggle as the column's TALK.
  - **MUTE**: when on, replies show as text and aren't spoken. It's in memory only and resets at launch. *(Claude's call: a small change in `CommsModel` that skips `speak` and goes straight to standby with the reply text.)*
  - **NEW CONVO**: `newConversation()`, which leaves the panel open.
  - **END**: only while a turn is under way (listening, or busy).

**MISSIONS.** These are the requests Josh has made in this conversation, one row per request (his decision), newest at the bottom, sized to fit:

| Status | When | Colour |
|---|---|---|
| `ACT` | the current turn is transcribing, working or speaking | `pillNext`, with a sweep |
| `WAIT` | the current turn is awaiting approval; the row has **APPROVE** and **DENY** | `warn` |
| `DONE` | she answered | `dim` |
| `DENIED` | she answered but tools were denied | `warn` |
| `FAULT` | the turn failed | `alert` |
| `ENDED` | he ended it himself (END, or the flyout's close cap or Esc) before she answered; if she had already answered, the row stays `DONE` | `dim` |

- **Rows.** Every request is a row, small talk included. Josh chose this knowing MISSIONS overlaps LOG until away missions exist.
- **Titles.** Each row's title is what he said, on one line, truncated.
- **Header.** It counts active rows and finished rows.
- *(Claude's call)* The `ENDED` status, so a turn he stopped on purpose doesn't show in the fault colour.
- **Model.** Each exchange needs to keep its mission status, so `CommsExchange` gains a status.
- **Phase 3.** How away missions join this section is decided with phase 3, not here.

**LOG.**

- The conversation, newest at the bottom. Reuse `CommsLog`.
- It takes whatever height is left, with a minimum of about 120 pt.
- The oldest lines scroll off the top, so the newest are always visible.

**SYS.**

- One line: mlx-audio online or offline, from the existing health check.
- With room left, it can add the short session id.
- The bottom elbow and stardate bar close the panel, as the column's last section does.

### The flyout changes

The flyout stays as built, with two additions:

- **DOCK ▸**: a cap in its frame that switches to panel mode.
- With `visualizerInFlyout`, the strip uses the chosen visualizer at 58 pt tall (beside its label) while listening and speaking, instead of `Meter` and `SpectrumBars`. The other states keep today's strip.

### Visualizers

All four draw with SwiftUI `Canvas`, using theme roles rather than fixed colours, so every theme works. Strokes keep the same width at any size, as `non-scaling-stroke` does in the mockups.

**Inputs.**

| State | What drives it |
|---|---|
| speaking | `SpectrumFrame` from `CommsController.spectrum` |
| listening | real bands if the mic is fed through a second `SpectrumAnalyzer` |
| working | synthetic animation |
| standby | a still frame |
| approval | the standby look, with the label `APPROVAL` in `warn` |
| error | the standby look in `alert`, with the label `FAULT` |

- **Listening without real bands.** If the mic isn't fed through an analyzer, synthesize the bands from `level` with a flat shape that's lower at the ends. The builder decides which.
- **Mic sample rate.** The analyzer covers up to 16 kHz, so feed it from the mic tap before the 16 kHz downsample.
- **Frame rate.** Animated states redraw at up to 30 fps.
- **Labels.** Ring and bloom show the state label in their centre when drawn at 150 pt or more.

**Palettes by state** (theme roles; the first is the main colour):

| State | Main | Hot | Third |
|---|---|---|---|
| speaking | `info` | `accent` | `warn` |
| listening | `accent` | `warn` | `cap` |
| working | `pillNext` | `info` | `railTop` |
| standby | `railCore` | `railTop` | `pillAllDay` |

**Smoothing.** Each band takes `max(new, previous × 0.82–0.86)`, which gives a fast rise and a slow fall. The analyzer's frames already fall this way. Apply it to synthetic input too.

#### A · Sensor ring (`ring`, default)

These figures are in mockup units, a 476-unit box. Scale them to the drawn size.

- **Bars.** 112 radial bars start at radius 122 and are 4 + v × 82 long.
  - Bar *i* reads band `k < 28 ? k : 55 − k`, where `k = floor(i / 112 × 56)`. So the bands run from the bass at the top to the highs at the bottom on each side, mirrored left and right.
  - Bars are the main colour, or the hot colour above 0.72. Opacity is 0.35 + 0.65 × v.
- **Rings.**
  - A solid ring at r 112 in `text`, 85% opacity.
  - A dashed ring at r 90 (5 on, 7 off) that turns slowly while animated.
  - A dotted ring at r 70.
  - A faint ring at r 222 and a dotted ring at r 206.
- **Loudness arc.** At r 232, starting at 12 o'clock, it covers loudness × 75% of the circle, in the hot colour.
- **Working.** A radar sweep lights bars within ±0.6 rad of an angle that turns at about 1.6 rad/s, with v = 0.45 at the centre of the sweep.
- **Standby.** All bars at v ≈ 0.05, still.
- **Mini size (under 120 pt).** 40 bars, with thinner strokes.

#### B · Bloom (`bloom`)

- **Traces.** Three closed polygons of 112 points, drawn with the same mirrored band mapping:
  - base 124, gain 70;
  - base 118, gain 45, offset 7 points;
  - base 132, gain 26, offset −11 points, in `warn` at 55% opacity.
- **Radius.** Each point's radius is base + v² × gain, plus a small wobble.
- **Glow.** A shadow-filter glow in the main colour.
- **Rotation.** The whole figure turns slowly, about 6°/s.
- **Flares.** While speaking or listening, up to 6 triangles rise from r 122 to 150 + v × 110. They sit at the strongest of every 9th point, for v ≥ 0.45.
- **Working.** A three-lobed wave turns around the ring.
- **Standby.** A near-circle.

#### C · Ripple field (`mesh`)

- **Grid.** A 41 × 24 wireframe grid in perspective: horizon at y 95 of 470, focal length 430, camera height 1.5.
  - Grid x runs from −6 to 6 in steps of 0.3.
  - Grid z runs from 1.6 to 10.1 in steps of 0.37.
  - The centre of the grid (x 0, z 5.2) is **now**.
- **History.** Keep the last 80 loudness values (one per frame; loudness is the mean band level).
- **Height.** A point at distance *d* from the centre takes the history value at index `min(79, floor(d × 5))`, multiplied by:
  - `e^(−0.3d)`;
  - `0.55 + 0.45 cos(4d − 7t)`;
  - a fixed per-point noise factor of 0.5–1.3, from a seeded table so it's stable.

  Points within 1.2 of the centre also add the current loudness. So sound travels outward and fades.
- **Lines.** Rows are drawn back to front, then columns. A line whose highest point is above 0.22 is "hot": hot colour at 95% opacity. Other lines are the main colour at 60%.
- **Working.** A pulse goes into the history every 1.4 s.
- **Standby.** Flat, still.
- **Shape.** It's wide (3:2), so size it by height.

#### D · Signal trace (`scope`)

- **Energies.** There are three energies:
  - low, the mean of bands 0–6;
  - mid, bands 7–17;
  - high, bands 18–27.
- **Waves.** Each is drawn as a wave across a scope grid, plus a mirrored copy below the centre line at 60% amplitude and 35% opacity:

  | Wave | Gain | Cycles | Speed | Stroke |
  |---|---|---|---|---|
  | low | 130 | 2.2 | 5 | 2.5 |
  | mid | 95 | 3.6 | 7 | 1.8 |
  | high | 60 | 6.2 | 9 | 1.2 |

- **Taper.** Each wave is multiplied by `sin²(πu)` across its width, so it tapers to nothing at both ends.
- **Shape.** Each wave is `sin(2π·f·u + speed·t) × 0.7 + sin(2π·1.9f·u − 0.6·speed·t) × 0.3`.
- **Colours.** The three colours are the state palette in order, with a light glow.
- **Working.** A low, slow wave on the first trace only.
- **Standby.** A flat line.
- **Shape.** It's wide (9:5), so size it by height.

### Code layout (proposed)

Keep files under about 400 lines.

- `Sources/VizSignal.swift`: pure math with no SwiftUI, so it can be tested:
  - the mirrored band mapping;
  - smoothing;
  - low, mid and high energies;
  - the mesh's loudness history and projection;
  - the scope's taper;
  - the synthetic inputs for working and standby.
- `Sources/VizRing.swift`, `VizBloom.swift`, `VizMesh.swift`, `VizScope.swift`: one `Canvas` view each.
- `Sources/DaxVisualizer.swift`: picks one of the four from config and handles size and mini mode.
- `Sources/CommsSidePanel.swift`: the window, its placement, levels and the reveal sequence.
- `Sources/CommsSidePanelViews.swift`: the five sections.
- `Config.swift` gets an in-place setter for a key inside the `dax` block, generalizing `setTheme`.
- `main.swift` gets the two submenus.
- `CommsModel` gets:
  - a display-mode check for auto-close and which surface opens;
  - `endTurn()`;
  - mute;
  - a status on each exchange.

### Delivery

Build it on a new branch stacked on the COMMS phase 1 branch (`claude/comms-push-to-talk-b9dd7d`, PR #5), with its own PR saying "Part of #4". Rebase it onto `main` once #5 merges. That keeps phase 1's review separate. *(Claude's call.)*

### Testing

- **Unit tests in `tests/`:**
  - `DaxConfig` parsing of the three keys, including defaults and bad values;
  - the in-place config writer: replacing and inserting a key in the `dax` block keeps the rest of the file byte for byte, and leaves a top-level key of the same name alone;
  - the band mapping (bar 0 reads band 0 and bar 56 band 27; bar *i* and bar 111 − *i* read the same band);
  - smoothing;
  - energy splits;
  - the mesh history (pushing past 80 drops the oldest; index by distance);
  - the scope taper (zero at both ends);
  - the model:
    - in panel mode, nothing auto-closes;
    - `endTurn()` stops the turn and keeps `isOpen`;
    - mute skips speech;
    - exchange statuses follow the turn through working, approval, done, denied, fault and ended.
- **Offline renders** per the skill's "Seeing it without the screen":
  - each visualizer in each state at panel size and at mini size;
  - the side panel in standby, listening, working, speaking, approval and error;
  - the flyout with DOCK.

  Use scratch config and task files. Never call `model.start()` in a render.
- **By hand:**
  - the hotkey doesn't steal focus with the panel in either mode;
  - the reveal and its reverse;
  - hiding mid-turn;
  - switching modes mid-turn;
  - the panel next to an open TASKS backlog;
  - desktop icons are clickable once it's hidden;
  - CPU in standby with the panel out (it should stay near idle).

## Left to the builder

- Exact type sizes, paddings and pill widths, within the mockups' look.
- Where DOCK ▸ sits in the flyout.
- Whether listening draws real mic bands or synthesized ones.
- How the level rule is shared between `FlyoutWindow` and the side panel.
- How many MISSIONS rows show before the oldest drop off, and the exact SYS line.
- Easing curves, within the durations given.
