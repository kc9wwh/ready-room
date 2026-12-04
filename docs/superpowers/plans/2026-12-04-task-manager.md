# Task Manager Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A TASKS section on the Ready Room panel showing 5 pinned todos, with one morphing LCARS flyout (detail / new / backlog / backlog+detail) that grows out to the right, stored in `~/.config/ready-room/tasks.json`.

**Architecture:** A Foundation-only core (`TodoModel`, `TodoFile`, `TodoGeometry`) holds the data rules, persistence and flyout layout math, and is unit-tested by a small standalone runner. A `@MainActor` `TodoStore` owns the list, debounced saves and reloads. The panel leaves a fixed-size slot for TASKS; a click-taking overlay window draws the rows over it (same pattern as `AudioControlsWindow`), and one `NSPanel` flyout to the right of the column renders every mode and animates between them.

**Tech Stack:** Swift 5 mode, SwiftUI + AppKit, macOS 14, built by one `swiftc` call (no SPM, no Xcode).

**Spec:** `docs/superpowers/specs/2026-12-04-task-manager-design.md`

## Global Constraints

- Builds with `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift` and the command-line tools only.
- No `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState`, `#Preview` anywhere in `Sources` (CI greps for them). Use `ObservableObject` + `@Published`.
- No third-party code.
- File: `~/.config/ready-room/tasks.json` (`AppConfig.directory` + `tasks.json`), `"version": 1`, schema exactly as in the spec.
- Max 5 pinned open tasks; title trimmed, required, ≤ 200 chars; notes ≤ 10,000 chars.
- Saves are atomic, debounced 0.5 s, flushed on flyout close and app termination.
- The main panel window stays `ignoresMouseEvents = true`.
- Flyout: `.floating` while key; desktop-icon level + 1 when not key; stays open when unfocused.
- Backlog grows upward from the TASKS header, clamped to the screen's visible frame.
- Immutability: model mutations return new values (`TodoList` methods return a new `TodoList`).
- Commit messages: conventional (`feat:`, `test:`, `docs:` …), ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Spec names files `Task*.swift`; this plan uses `Todo*` to avoid colliding with Swift's `Task` type. Same responsibilities.

## Review Focus

1. A hand-edited `tasks.json` with 7 pinned tasks, blank titles, `"due": "12/8"`, or duplicate ids → loads, shows at most 5, drops blanks, nulls bad dates, keeps first duplicate. *(Task 1: `testDecodeSanitizes`)*
2. A `tasks.json` that isn't valid JSON → backed up to `tasks.json.bad-<timestamp>`, never overwritten, warning shown. *(Task 2: `testCorruptFileIsBackedUp`)*
3. Quitting with a pending debounced edit → the edit is on disk. *(Task 2: `testFlushWritesPendingImmediately`; Task 3 wires `applicationWillTerminate`)*
4. Flyout opened from a row near the bottom of a short screen, or at `layout.scale` 1.5 → panel stays fully on screen. *(Task 1: `testGeometryClamps`)*
5. A due date of today crossing midnight → yesterday's `TODAY` becomes overdue on the next tick. *(Task 1: `testDueStatus`; row labels compute from `model.now`)*

---

### Task 1: Core model, rules and flyout geometry (pure, tested)

**Files:**
- Create: `Sources/TodoModel.swift`, `Sources/TodoGeometry.swift`
- Create: `tests/main.swift`, `tests/run.sh`
- Modify: `.github/workflows/build.yml` (add a step `Run task store tests` → `bash tests/run.sh` after Compile)

**Interfaces:**
- Produces (`TodoModel.swift`, Foundation only):
  - `enum TodoPriority: String, Codable, CaseIterable { case none, low, medium, high }` with `var rank: Int` (high 3 … none 0) and `var letter: String` (`"H" "M" "L" ""`).
  - `struct DayDate: Codable, Hashable, Comparable` — encodes as `"yyyy-MM-dd"`; `init?(string: String)`, `init(_ date: Date, calendar: Calendar = .current)`, `var string: String`, `func date(calendar: Calendar = .current) -> Date` (start of that day).
  - `struct TodoItem: Codable, Identifiable, Equatable` — `id: UUID, title: String, notes: String, priority: TodoPriority, due: DayDate?, pinned: Bool, done: Bool, created: Date, completed: Date?`; `var code: String` (first 4 hex chars of `id`, uppercased).
  - `enum DueStatus { case none, future, today, overdue }`; `TodoItem.dueStatus(now: Date, calendar: Calendar = .current) -> DueStatus`.
  - `enum TodoSort: String, CaseIterable { case priority, due, created, title }`.
  - `enum TodoLimits { static let maxPinned = 5; static let titleMax = 200; static let notesMax = 10_000 }`.
  - `struct TodoList: Equatable { let items: [TodoItem] }` with:
    - `static func decode(_ data: Data) throws -> TodoList` (sanitizes; see test) · `func encode() throws -> Data` (pretty, sorted keys, ISO-8601 dates, `version: 1`)
    - `var panel: [TodoItem]` (pinned ∧ ¬done, ordered priority desc → due asc, nil last → created asc, first 5) · `var pinnedCount: Int` · `var canPin: Bool`
    - `func sorted(by: TodoSort, ascending: Bool, done: Bool) -> [TodoItem]` (filters to `done` state; ties break on `created`)
    - `func adding(title: String, now: Date) -> (TodoList, TodoItem)?` (nil if title blank; auto-pins if `canPin`)
    - `func replacing(_ item: TodoItem) -> TodoList` (re-sanitizes; a blank title keeps the old title)
    - `func pinning(_ id: UUID, _ pinned: Bool) -> TodoList` (no-op when pinning and `!canPin`)
    - `func completing(_ id: UUID, now: Date) -> TodoList` (done, unpinned, `completed = now`) · `func reopening(_ id: UUID) -> TodoList` · `func removing(_ id: UUID) -> TodoList`
    - `func merged(disk: TodoList, keeping editing: UUID?) -> TodoList` (disk wins for every id except `editing`, whose local copy wins if it still exists on disk; if it's gone from disk, it's gone)
- Produces (`TodoGeometry.swift`, CoreGraphics only), all in screen coordinates (bottom-left origin):
  - `enum TodoGeometry` with `static func detailRect(anchorY: CGFloat, x: CGFloat, size: CGSize, bounds: CGRect) -> CGRect` (vertically centered on `anchorY`, clamped inside `bounds`) and `static func backlogRect(headerBottomY: CGFloat, x: CGFloat, size: CGSize, bounds: CGRect) -> CGRect` (bottom edge at `headerBottomY`, grows upward; height = `min(size.height, bounds.maxY - headerBottomY)`; x clamped so the rect fits in `bounds`). Sizes at scale 1: detail `340×300`, backlog `380×` up to column height; callers multiply by `layout.scale`.

- [ ] **Step 1: Write `tests/run.sh` and a failing `tests/main.swift`**

`run.sh`: `set -euo pipefail`; `mkdir -p build`; `swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/TodoModel.swift Sources/TodoGeometry.swift tests/main.swift -o build/todo-tests && build/todo-tests` (later tasks append `Sources/TodoFile.swift Sources/TodoStore.swift` to this list). `main.swift` defines `func check(_ ok: Bool, _ msg: String, line: Int = #line)` that records failures, runs every `test…()` function, prints a summary, and `exit(1)` on any failure. Tests (fixed `Calendar` with `TimeZone(identifier: "America/Chicago")`):
- `testRoundTrip`: a list of 3 items encodes then decodes `==`; encoded JSON contains `"version" : 1` and `"due" : "2026-12-08"`.
- `testDecodeSanitizes`: input with 7 pinned open items, one `"title": "   "`, one `"due": "12/8"`, one `"priority": "urgent"`, one 250-char title, a duplicated id → blank dropped; bad due → `nil`; unknown priority → `.none`; title truncated to 200; first duplicate kept; `panel.count == 5`.
- `testPanelOrder`: high/no-due, high/due Dec 5, medium/due Dec 1, none → order is high-Dec5, high-nil, medium-Dec1, none.
- `testPinLimit`: with 5 pinned, `pinning(x, true)` returns an unchanged list; `canPin == false`; `adding` creates the item unpinned.
- `testSorts`: each `TodoSort`, ascending and descending, on 4 fixture items, asserts the exact id order; `done: true` returns only done items.
- `testCompleteReopen`: `completing` sets `done`, clears `pinned`, sets `completed`; `reopening` clears both and leaves it unpinned.
- `testMerge`: disk changes item A's title and deletes C; local edits B; `merged(disk:keeping: B)` has disk's A, local B, no C. With `keeping: C`, C is still gone.
- `testDueStatus`: due today → `.today` at 23:59; same item at 00:01 next day → `.overdue`; tomorrow → `.future`; nil → `.none`.
- `testGeometryClamps`: `bounds = (0,0,1440,900)`; `detailRect(anchorY: 20, …, size: 340×300)` has `minY == 0`; `anchorY: 450` → `midY == 450`; `backlogRect(headerBottomY: 200, …, size: 380×2000)` has `minY == 200`, `maxY == 900`; `size: 380×300` → `maxY == 500`; `x: 1300` → `maxX <= 1440`; repeat with sizes ×1.5.

- [ ] **Step 2: Run to verify it fails** — `bash tests/run.sh` → compile errors (types not defined).
- [ ] **Step 3: Implement `TodoModel.swift` and `TodoGeometry.swift` to the interfaces above.** Decode through a lenient intermediate (`[String: Any]` via `JSONSerialization`, or `Decodable` with per-field `try?`) so one bad field never rejects the file; only invalid JSON or a non-object root throws.
- [ ] **Step 4: Run** `bash tests/run.sh` → `all N tests passed`, exit 0. Also run the full `swiftc` compile from Global Constraints → no errors.
- [ ] **Step 5: Commit** `test:`/`feat: add todo model, rules and flyout geometry` (include `build.yml`).

### Task 2: File persistence and the store

**Files:**
- Create: `Sources/TodoFile.swift`, `Sources/TodoStore.swift`
- Modify: `tests/main.swift`, `tests/run.sh` (add both sources)

**Interfaces:**
- Consumes: `TodoList.decode/encode/merged`, `TodoItem`.
- Produces:
  - `enum TodoLoad { case ok(TodoList), missing, corrupt(backup: URL) }`
  - `struct TodoFile { let url: URL; static let standard: TodoFile` (`AppConfig.directory/tasks.json` — but `TodoFile.swift` must not reference `AppConfig`; build the path from `FileManager.default.homeDirectoryForCurrentUser` + `.config/ready-room/tasks.json`)`; func load(now: Date = Date()) -> TodoLoad; func save(_ list: TodoList) throws; func modificationDate() -> Date? }` — `save` creates the directory, writes `Data.write(to:options: .atomic)`; `load` on bad JSON moves the file to `tasks.json.bad-<yyyyMMdd-HHmmss>` and returns `.corrupt`.
  - `@MainActor final class TodoStore: ObservableObject` — `@Published private(set) var list: TodoList`, `@Published private(set) var warning: String?` (`"TASKS FILE UNREADABLE · BACKED UP"` after `.corrupt`, cleared on the next successful save), `var editing: UUID?`; `init(file: TodoFile, debounce: TimeInterval = 0.5)`; `func apply(_ change: (TodoList) -> TodoList)` (publishes, schedules save); `func flush()` (cancels the timer, saves now if dirty); `func reloadIfChanged()` (compares mod date to the last one it read or wrote; merges with `editing`); `var hasPendingSave: Bool`.

- [ ] **Step 1: Write failing tests** (temp dir per test via `FileManager.default.temporaryDirectory` + UUID):
  - `testMissingFileLoadsEmpty`: `.missing`; store `list.items.isEmpty`; nothing written until `apply`.
  - `testSaveLoadRoundTrip`: save, load → `.ok` equal.
  - `testCorruptFileIsBackedUp`: write `"{nope"`; load → `.corrupt(backup)`; backup exists with the original bytes; original path no longer exists; `TodoStore.warning != nil`.
  - `testFlushWritesPendingImmediately`: store with `debounce: 60`; `apply { $0.adding(title: "x", now: d)!.0 }`; `hasPendingSave == true`; `flush()`; file on disk decodes with 1 item.
  - `testReloadMergesExternalEdit`: store loaded with A, B; `editing = B`; local edit to B (`apply`, not flushed); externally write a file where A's title changed (bump the mod date by setting `.modificationDate` attribute +1 s); `reloadIfChanged()` → A has the disk title, B has the local edit; `hasPendingSave` still true.
- [ ] **Step 2: Run** `bash tests/run.sh` → fails to compile.
- [ ] **Step 3: Implement** `TodoFile` and `TodoStore`. The debounce is a `Timer` on the main run loop (tests that need it use `flush()`, not waiting).
- [ ] **Step 4: Run** `bash tests/run.sh` → all pass; full `swiftc` compile passes.
- [ ] **Step 5: Commit** `feat: persist tasks to tasks.json with debounced atomic saves`.

### Task 3: Wire into config, model and app lifecycle

**Files:**
- Modify: `Sources/Config.swift` (`var tasksEnabled = true`; parse `dict(root["tasks"])["enabled"]`)
- Modify: `Sources/Model.swift` (`let todos = TodoStore(file: .standard)`; `var showTasks: Bool { cfg.tasksEnabled }`; call `todos.reloadIfChanged()` in `tick`; forward `todos.objectWillChange` into `objectWillChange` so the panel's warning line updates)
- Modify: `Sources/main.swift` (`applicationWillTerminate` → `model.todos.flush()`; install a hidden main menu with an Edit submenu: Undo ⌘Z, Redo ⇧⌘Z, Cut ⌘X, Copy ⌘C, Paste ⌘V, Select All ⌘A, wired to the standard first-responder selectors)
- Modify: `Resources/config.example.json` (`"tasks": { "enabled": true }`), `README.md` (config table row for `tasks`, "What it connects to" note that tasks live only in `~/.config/ready-room/tasks.json`, Menu bar section mentions the TASKS rows and flyout as the second clickable exception)

- [ ] **Step 1: Make the changes above.**
- [ ] **Step 2: Verify** full `swiftc` compile passes; `python3 -m json.tool Resources/config.example.json` passes; `bash tests/run.sh` passes; CI macro grep (`grep -rnE '@(State|Observable|Bindable|Entry|FocusState)\b|#Preview' Sources`) prints nothing.
- [ ] **Step 3: Commit** `feat: load tasks at launch and flush on quit`.

### Task 4: TASKS section and its click-taking overlay

**Files:**
- Create: `Sources/TodoSection.swift`, `Sources/TodoFlyout.swift` (stub state only)
- Modify: `Sources/Views.swift` (`RootView`: insert the TASKS `LSection` between AGENDA and AUDIO; move `bottom:`/stardate bar so the last shown section of AGENDA/TASKS/AUDIO carries it; add `.onPreferenceChange(TodoSlotFrame.self) { model.todoSlotFrame = $0 }`)
- Modify: `Sources/Model.swift` (`@Published var todoSlotFrame: CGRect?`)
- Modify: `Sources/main.swift` (create `TodoRowsWindow` beside `audioControls`; call its `place()` wherever `audioControls.place()` is called)

**Interfaces:**
- Consumes: `TodoStore.list.panel`, `TodoItem.dueStatus`, `TodoList.completing`, `Theme`, `lfont`, `surface`, `FirstClickHostingView`, `PressDim`.
- Produces:
  - `struct TodoSlotFrame: PreferenceKey` (CGRect?, same reduce as `AudioControlsFrame`).
  - `enum TodoMetrics { static let headerHeight: CGFloat = 24; static let rowHeight: CGFloat = 25; static let rows = 5; static var height: CGFloat }` (header + 5 rows + spacing).
  - `struct TodoSlot: View` — clear, full width, `TodoMetrics.height` tall, reports `TodoSlotFrame` in `.named(RootView.space)`; shows `store.warning` in `warn` under the slot when set.
  - `struct TodoRows: View` (`@ObservedObject model: Model`, `@ObservedObject flyout: TodoFlyoutState`) — header: `＋` pill and `BACKLOG n` pill (n = open count); 5 rows: priority pill (tap → `completing`), uppercased title, due label (`TODAY` `warn`, overdue `alert` as `MMM d`, future `dim` `MMM d`); empty slots show a dim `·`. Row tap → `flyout.toggle(.detail(id))`; selected row tinted `accent`. Every hit area gets the `opacity(0.02)` backing.
  - `@MainActor final class TodoRowsWindow` — copy of `AudioControlsWindow`'s setup (desktop-icon level + 1, non-activating, `FirstClickHostingView`), placed over `model.todoSlotFrame` × scale; `func place()`; `func rowCenterY(_ index: Int) -> CGFloat?` and `var headerBottomY: CGFloat?` in screen coords (used by Task 5).
  - `TodoFlyoutState` is defined in Task 5; for this task create it in `TodoFlyout.swift` as a stub `@MainActor final class TodoFlyoutState: ObservableObject { @Published var target: TodoFlyoutTarget?; func toggle(_ t: TodoFlyoutTarget) }` with `enum TodoFlyoutTarget: Equatable { case detail(UUID), new, backlog, backlogDetail(UUID) }`. Task 5 fills in the rest.

- [ ] **Step 1: Implement the above.**
- [ ] **Step 2: Verify** compile + macro grep + `bash tests/run.sh`.
- [ ] **Step 3: Manual check** — `./install.sh`, then with a hand-written `tasks.json` of 7 tasks: TASKS sits between AGENDA and AUDIO; 5 rows in panel order; tapping a priority pill removes the task from the panel and `tasks.json` shows `"done": true` within 1 s; desktop icons under AGENDA still take clicks; check with Spotify closed (TASKS carries the stardate bar) and open (AUDIO carries it); check `outline` theme and `layout.scale` 1.5.
- [ ] **Step 4: Commit** `feat: add TASKS section with clickable rows`.

### Task 5: Flyout window, modes and focus behavior

**Files:**
- Modify: `Sources/TodoFlyout.swift`
- Modify: `Sources/main.swift` (own a `TodoFlyoutWindow`; menu items `New Task…` and `Backlog` after the Join item, calling `flyout.open(.new)` / `.open(.backlog)`)

**Interfaces:**
- Consumes: `TodoRowsWindow.rowCenterY(_:)`, `.headerBottomY`, `TodoGeometry`, `TodoStore` (`editing`, `flush`).
- Produces:
  - `TodoFlyoutState` (complete): `@Published var target: TodoFlyoutTarget?`, `@Published var expanded: Bool` (drives the grow animation), `@Published var sort: TodoSort = .priority`, `@Published var ascending = false`, `@Published var showDone = false`, `@Published var focused: Bool`; `func toggle(_:)` (same target → close; other → switch), `func open(_:)`, `func close()`. Setting `target` keeps `store.editing` in sync (the detail's id, else nil).
  - `final class TodoFlyoutPanel: NSPanel` — borderless, clear, no shadow, `canBecomeKey == true`, `cancelOperation(_:)` → `state.close()`.
  - `@MainActor final class TodoFlyoutWindow: NSObject, NSWindowDelegate` — `init(model: Model, state: TodoFlyoutState, rows: TodoRowsWindow)`; observes `state.target` and frames; window frame = from column's right edge to `screen.visibleFrame.maxX`, full column height; computes the content rects with `TodoGeometry` and publishes them to the views (e.g. `@Published var panelRect: CGRect`, `@Published var cascadeRect: CGRect?`, `@Published var anchorY: CGFloat`, in the flyout's own top-left view coordinates); on open: `NSApp.activate(ignoringOtherApps: true)`, `makeKeyAndOrderFront`; `windowDidBecomeKey` → `level = .floating`, `state.focused = true`; `windowDidResignKey` → level desktop-icon + 1, `state.focused = false`; on close: `store.flush()`, wait for the shrink animation, `orderOut`.
- Narrow-screen fallback (builder's call per spec): if `backlog + detail` doesn't fit, `backlogDetail` shows only the detail with a `‹ BACKLOG` cap that sets `target = .backlog`.

- [ ] **Step 1: Implement** with placeholder content (a themed rounded rectangle labelled with the mode) so window behavior can be checked before Task 6.
- [ ] **Step 2: Verify** compile + macro grep + tests.
- [ ] **Step 3: Manual check** — row click opens a rect aligned with that row; same row closes; other row moves it; BACKLOG opens upward from the header; menu `New Task…` works with a maximized window covering the area (flyout floats in front); clicking into another app drops it behind that app and leaves it visible on the desktop; clicking it brings it forward; Esc closes; clicks on transparent areas of the flyout window reach the desktop.
- [ ] **Step 4: Commit** `feat: add task flyout window with float-while-focused`.

### Task 6: Flyout views and the grow animation

**Files:**
- Create: `Sources/TodoFlyoutViews.swift`
- Modify: `Sources/TodoFlyout.swift` (swap placeholder for the real root view)

**Interfaces:**
- Consumes: everything above.
- Produces:
  - `struct TodoFlyoutRoot: View` — draws the connector bar from x = 0 at `anchorY` to the panel, then the panel(s); animation driven by `state.expanded`: bar extends (0.12 s), panel width 0 → full (0.3 s ease-out) with height growing from `TodoMetrics.rowHeight` around the anchor, content opacity in the last 0.1 s; reverse on close. Mode switches animate `panelRect` changes with `.easeInOut(0.25)`. Frame: LCARS rounded panel, left elbow/rail in `railAgenda` joining the bar, header bar with `TASK <code>` / `NEW TASK` / `BACKLOG` and a close cap; stroked in the outline theme.
  - `@MainActor final class TodoEditor: ObservableObject` — `@Published var draft: TodoItem`; `init(store: TodoStore, item: TodoItem?)` (nil = new); every change calls `store.apply { $0.replacing(draft) }` (new: first non-blank title calls `adding`, then switches to editing that id; closing with a blank title creates nothing).
  - `struct TodoDetailView: View` — title `TextField`, priority pills `NONE LOW MED HIGH`, due pills `TODAY TOMORROW +1 WK CLEAR` + `DatePicker(.compact, displayedComponents: .date)`, notes `TextEditor` (≤ 10,000 chars), `PIN/UNPIN` (disabled showing `5/5` when full), `DONE/REOPEN`, `DELETE` (first tap shows `CONFIRM`, second within 3 s deletes and closes). Title field focused on open for `.new` via AppKit: after the window becomes key, find the first `NSTextField` in the hosting view and `makeFirstResponder` it.
  - `struct TodoBacklogView: View` — `OPEN / DONE` toggle, sort pills `PRIORITY DUE CREATED TITLE` (tapping the active one flips `ascending`, shown with ▲/▼), `PINNED n/5`, scrolling rows (pin toggle, priority letter, title, due); row tap → `.backlogDetail(id)`; the selected backlog row is the cascade's anchor.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Verify** compile + macro grep + tests.
- [ ] **Step 3: Manual check (the feel)** — record a short screen capture for Josh of: open detail from row 3, edit notes, switch to row 1, open BACKLOG, sort by DUE then flip, pin a task (panel updates), open a backlog task (cascade), close. Check: edits survive closing and `killall ReadyRoom` mid-typing (≤ 0.5 s loss at most, flush on quit); ⌘C/⌘V/⌘Z work in the title and notes; hand-edit another task in `tasks.json` while editing → both changes survive; all 5 themes; scale 1.5.
- [ ] **Step 4: Commit** `feat: add task detail, new task and backlog flyout views`.

### Task 7: Final review

- [ ] **Step 1:** Re-read the spec's Goals and Anti-goals and tick each against the running app.
- [ ] **Step 2:** Update `README.md` header text if it lists panel contents (add "your top five tasks").
- [ ] **Step 3:** `bash tests/run.sh`, full compile, macro grep, `bash -n install.sh`.
- [ ] **Step 4: Commit** any doc fixes; push and open the PR (base `main`).
