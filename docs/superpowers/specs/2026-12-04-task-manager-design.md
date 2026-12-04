# Task manager (TASKS section + grow-out flyout) — design

Date: 2026-12-04 · Status: awaiting approval

## Intent

Josh wants his todo list on the Ready Room panel, next to his calendar, in the same LCARS look. The panel shows only the five tasks he picked as his focus. Everything else (the full backlog, adding, editing) happens in LCARS panels that **grow out to the right** of the column, lined up with whatever opened them, so it feels like the desktop is painting a new screen rather than opening an app window.

## Goals

- A **TASKS** section between AGENDA and AUDIO, always 5 rows tall, showing the user's pinned tasks.
- In the TASKS header: a **+** button (new task) and a **BACKLOG** button (full list).
- Click a task row → a **detail** panel grows to the right, vertically aligned with that row.
- **+** and **BACKLOG** grow out to the right the same way, aligned with the TASKS header.
- Each task has a title, **notes**, **priority**, **due date**, done state, and a pinned flag.
- The backlog lists every task, is **sortable**, and is where the user picks which 5 are pinned.
- Tasks are stored in `~/.config/ready-room/tasks.json` and nowhere else.

## Non-goals

- No sync (Reminders, iCloud, other apps). This was decided: tasks are visible only on this panel.
- No subtasks, tags, projects, recurrence, reminders/notifications, or attachments.
- No drag-and-drop reordering.
- No multiple lists.

## Anti-goals (it's a failure even if it works)

- The column stops being click-through: desktop icons and files under it become unreachable. Only the TASKS section (and the flyout while open) may take clicks.
- The flyout looks like a normal macOS window or sheet (title bar, system chrome, shadow) rather than an LCARS panel growing out of the column.
- An edit is lost because the panel closed, the app quit, or the file was written mid-crash.
- A build that needs full Xcode. `install.sh` and CI build with the command-line tools only, and CI rejects `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState` and `#Preview`.

## Constraints from the existing code

- One `swiftc` invocation over `Sources/*.swift`, macOS 14+, Swift 5 mode, no packages, no test target.
- The main panel window ignores every mouse event and sits at desktop level + 1, below the desktop icons.
- The precedent for something clickable: `AudioControlsWindow` ([Sources/AudioControls.swift](../../../Sources/AudioControls.swift)). The panel leaves an empty slot, reports its frame through a `PreferenceKey`, and a borderless non-activating `NSPanel` at desktop-icon level + 1 is laid exactly over it, using `FirstClickHostingView` so the first click lands. The window server passes clicks through fully transparent pixels, so hit areas need a near-invisible backing (`opacity(0.02)`).
- The app is `LSUIElement` (no Dock icon) and is never the active app today. Typing into a text field requires the flyout window to become key, which means activating the app while the flyout is open.
- All state is ObservableObject + `@Published`; panel layout is scaled by `layout.scale`.
- Config is reloaded from `~/.config/ready-room/config.json` every 15 s by modification date.

## Approaches considered

1. **One morphing flyout panel** — *chosen by Josh.* The TASKS rows and header buttons get a click-catching overlay like the audio buttons. One flyout window sits to the right of the column and switches between modes (detail, backlog, new), reshaping between them. One window to position, animate and give keyboard focus to; mode changes can be a smooth reshape.
2. **Separate windows per mode** — rejected. Three windows to place, animate and juggle focus between; they can overlap badly.
3. **Make the whole panel clickable** — rejected. Kills click-through for the whole column (anti-goal).

## Design

### Data: `tasks.json`

```json
{
  "version": 1,
  "tasks": [
    {
      "id": "UUID",
      "title": "Ship FR for Acme",
      "notes": "free text",
      "priority": "high",          // none | low | medium | high
      "due": "2026-12-08",         // date only, local calendar day, or null
      "pinned": true,
      "done": false,
      "created": "2026-12-04T15:20:00Z",
      "completed": null             // ISO-8601 timestamp when done
    }
  ]
}
```

- Written atomically (write temp file + rename) after every change, debounced ~0.5 s while typing, and flushed immediately when the flyout closes and on app termination.
- Reloaded when the file's modification date changes (checked on the existing 15 s tick), so hand edits work like config edits.
- If a reload happens while the flyout is editing a task, the reload is merged by `id`: every task takes the file's version except the one open in the flyout, whose in-flight edit wins and is written on the next save. A task deleted by hand while open stays deleted and the flyout closes. *(Claude's call.)*
- Ready Room is `LSUIElement` and has no main menu, so add a hidden Edit menu so ⌘C/⌘V/⌘X/⌘A/⌘Z work in text fields. *(Claude's call.)*
- Missing file → empty list, file created on first write. Unparseable file → renamed to `tasks.json.bad-<timestamp>`, start empty, and the TASKS section shows a one-line warning (`TASKS FILE UNREADABLE · BACKED UP`) until the next successful write.
- Validation at load and on edit: title trimmed, required, max 200 chars; notes max 10,000 chars; unknown priority → `none`; bad date → null; duplicate ids → keep first.
- At most 5 tasks may be `pinned` and not `done`. Extra pins in a hand-edited file are ignored on display (first 5 by panel order).

### TASKS section (on the panel)

```
│ AGENDA ...                              │
├─────────────────────────────────────────┤
│ TASKS 05 │  ＋   BACKLOG 12             │  ← header buttons (clickable)
│          │ ◖H│ SHIP FR FOR ACME   DEC 8 │  ← 5 fixed rows (clickable)
│          │ ◖M│ REVIEW PR 12       TODAY │
│          │ ◖ │ CALL VENDOR              │
│          │ ◖ │ ·                        │  ← empty slot, dim
│          │ ◖ │ ·                        │
├─────────────────────────────────────────┤
│ AUDIO ...                               │
```

- New `LSection` with code `TASKS`, between AGENDA and AUDIO; AGENDA keeps `maxHeight: .infinity` and gives up the space. The bottom elbow + stardate bar go on whichever section is last (AUDIO if shown, else TASKS).
- Rows follow the agenda row's look: a left pill holding the priority letter (H/M/L, blank for none) in a priority color, the title uppercased and truncated, the due date on the right (`TODAY` in `warn`, overdue in `alert`, otherwise `DEC 8` in `dim`).
- **Panel order of the 5:** priority (high first), then due date (soonest first, none last), then created. *(Builder's call is fine if this proves awkward.)*
- Tapping the priority pill marks the task done: it un-pins, drops off the panel, and its slot empties. No confirmation; undo is via the backlog's DONE view (un-mark).
- Empty slots are dim placeholders. A new task created with **+** is pinned automatically if a slot is free.
- The whole TASKS content area (header buttons + rows) is drawn by a click-taking overlay window, the same way the audio buttons are; the panel itself leaves a slot of the right size. `tasks.enabled: false` in config hides the section and windows.
- The selected row (the one whose detail is open) is highlighted, and the LCARS connector bar to the flyout starts from that row's right edge.

### The flyout

One borderless `NSPanel`, no shadow. **Float while focused** (Josh's decision): while the flyout is key it sits at `.floating` level, in front of other windows, so it's never typed into while hidden. When the user clicks into another app it resigns key, drops back to desktop-icon level + 1 (same as the audio buttons: above desktop icons, below every normal window) and stays open there, painted on the desktop. Clicking it again brings it back to the front. Its frame covers the area to the right of the column (from the column's right edge to the edge of the screen's visible frame, full column height); all drawing happens inside it and everything else is transparent, so clicks pass through to the desktop.

**Modes**

| Mode | Opened by | Aligned with | Content |
|---|---|---|---|
| `detail(task)` | clicking a task row | that row's vertical center (clamped to screen) | title field, priority pills `NONE LOW MED HIGH`, due-date pills `TODAY TOMORROW +1 WK CLEAR` + a compact date picker, notes editor, `PIN`/`UNPIN`, `DONE`/`REOPEN`, `DELETE` (second tap within 3 s confirms) |
| `new` | **+** | TASKS header | same as detail, title focused, empty; created on first non-empty title, discarded if title stays empty |
| `backlog` | **BACKLOG** | TASKS header; grows **upward** toward the top of the column (Claude's recommendation, Josh to confirm), clamped to the screen | filter `OPEN / DONE`; sort `PRIORITY / DUE / CREATED / TITLE` with ascending/descending toggle; pin count `PINNED 3/5`; one row per task with a pin toggle (disabled with `5/5` when full), priority, title, due |
| `backlog + detail` | clicking a task in the backlog | that backlog row | backlog stays; a second detail panel grows to the right of the backlog (LCARS cascade) |

**Animation (the "growing into a new screen" feel)**

1. A horizontal LCARS bar extends from the source (row or header) to the right edge of the column, ~0.12 s.
2. The panel grows from that bar's end: width 0 → full with an ease-out, ~0.3 s; height starts at the source row's height and expands vertically around the anchor.
3. Content fades in over the last ~0.1 s.
- Closing reverses the sequence, then the window is ordered out.
- Switching modes while open (e.g. detail → another row, or detail → backlog) reshapes the panel (animate y, height and width) rather than closing and reopening.
- The panel is a rounded LCARS frame: a colored elbow/rail on its left joining the connector bar, a header bar with the mode label (`TASK 3F2A`, `BACKLOG`, `NEW TASK`; the task code is the first 4 hex digits of its UUID, uppercased: stable, no extra field — *Claude's call*) and a close cap on the right, using theme colors (`railAgenda`, `accent`, `pill*`); the outline theme draws it stroked, as the rest of the panel does.

**Open/close rules**

- Clicking the same row again, the close cap, or pressing Esc closes the flyout.
- Clicking a different row switches to that task.
- While open, the app is activated and the flyout is key and floating, so typing goes there. When the user clicks into another app, the flyout drops back to desktop level and stays open, unfocused; edits are already saved.
- Changes save as they're made (debounced). There is no Save/Cancel.

### Menu bar

Add `New Task…` and `Backlog` items to the existing menu, which open the flyout in those modes. Cheap, and since the flyout floats while focused, it's a usable way in even when the column is covered by windows.

### Config

`tasks`: `{ "enabled": true }`, default enabled. Document it in the README table and `config.example.json`.

### Code layout (proposed)

- `Sources/TaskStore.swift` — the `Task` model (named to avoid clashing with Swift's `Task`, e.g. `TodoItem`), JSON coding, validation, sorting, pin rules, atomic load/save. No AppKit/SwiftUI, so it can be tested on its own.
- `Sources/TaskSection.swift` — the TASKS slot in the panel and the overlay view with header buttons and rows.
- `Sources/TaskFlyout.swift` — the flyout window controller (placement, levels, activation, key handling, mode state).
- `Sources/TaskFlyoutViews.swift` — the detail, new and backlog views and the grow animation.
- Editing state lives in an `ObservableObject` editor model; text focus is set through AppKit (`makeFirstResponder` on the hosted text field) since `@FocusState` isn't allowed.

### Testing

There's no test target and the build is one `swiftc` call. Add `tests/TaskStoreTests.swift` plus `tests/run.sh`, which compiles `Sources/TaskStore.swift` with the test file into a small executable that asserts and exits non-zero on failure; run it in CI's build job. It covers: round-trip coding, validation/clamping, corrupt-file backup, pin limit, panel ordering, each backlog sort, done/reopen. Window and animation behavior are checked by hand in the running app.

## Left to the builder

- Exact sizes (flyout widths ~340 pt detail / ~380 pt backlog at scale 1), durations and easing, within the feel described above.
- The priority colors (pick from existing theme roles; `alert`/`warn`/`info` for high/medium/low is a reasonable start).
- Whether the connector bar is drawn in the overlay window, the flyout window, or both.
- How the flyout handles a screen too narrow to fit backlog + detail side by side (e.g. detail replaces the backlog with a `‹ BACKLOG` back cap).
