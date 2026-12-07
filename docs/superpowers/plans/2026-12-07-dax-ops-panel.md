# Dax Ops & Approvals Sub-Panel Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a dedicated LCARS sub-panel that pops out to the left of Dax's right-side COMMS panel to display non-blocking away-team dispatch confirmations, structured information relays (interactive checklists, telemetry readouts, tagged lists, links), and unified Dax/mission tool approvals—so Dax can speak one short sentence (e.g., *"Team's away on M13—details on your display"*) instead of reading dense lists aloud.

**Architecture:** Introduce Foundation-only payload and state types (`DaxPanelModels`, `DaxPanelModel`) fed by two sources: (1) live app state (`CommsModel` approvals, `MissionControl` questions and active/finished missions) and (2) Ready Room's existing local MCP server (`MissionTools` / `MissionServer`), adding a `show_panel` tool and an optional `checklist` array on `start_mission`. Render the sub-panel inside a `CommsSidePanelWindow` with `growPhases = true` and dual `.content`/`.underlay` glass layers flush to the side panel's left edge, sharing left-side exclusivity with `DebriefDisplay` and `TerminalFlyoutWindow`, and participating in `CommsController`'s unified float/linger rules without stealing keyboard focus.

**Tech Stack:** Swift 5 mode, SwiftUI + AppKit, macOS 14, single `swiftc` call (`install.sh`); `claude -p` stream-json; local HTTP MCP (`127.0.0.1`); offline visual verification via `tools/comms`.

**Behavior Contract:**
- **Non-blocking dispatch confirmation:** Dax fires `start_mission` immediately and speaks one concise sentence. Ready Room pops out the sub-panel automatically as a visual confirmation receipt showing the mission chip, leader, live `WorkingSweep` activity, scope checklist, and a `CANCEL` pill (or Josh can hold `⌃⌥D` to follow up by voice, which Dax routes via `message_mission`).
- **Real approvals only block:** The amber `APPR` section appears only when Claude Code actually requests tool permission (`CommsState.awaitingApproval` or `MissionControl.questions`), showing full unwrapped command/tool details with `APPROVE` / `DENY`.
- **Structured relays over prose:** For finished mission digests, status updates, checklists, or links, Dax calls `show_panel` and gives a 1-sentence spoken pointer instead of reading the list aloud.

## Global Constraints

- macOS 14, `-swift-version 5`, one `swiftc` call (`install.sh`). **No SwiftUI macros** (`@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState`, `#Preview`). CI greps `Sources` and `tools` (comments included). Keep all view state in `ObservableObject` + `@Published`.
- Avoid long `+` chains of strings or arrays (CI's compiler gives up type-checking them). Build strings from parts and group new test arrays into a helper `let` before appending to `allTests` in `tests/main.swift` (as `mediaAndPlexTests` does).
- Every new Foundation-only source file goes in `tests/run.sh`'s `swiftc` list; every new test file's test list joins `allTests` in `tests/main.swift`.
- Ready Room never writes Dax's `.claude/settings.json` and passes no permission mode. Only read/display tools belong in `ClaudeRunner.missionTools` (`--allowedTools`).
- **Overlay & LCARS windowing rules (`.claude/skills/lcars-overlay-windows/SKILL.md`):**
  - Reuse `CommsSidePanelWindow` (`growPhases = true`, `OverlayLevel.decide`, `PanelBackdrop(..., railOnRight: true)`); never animate `NSWindow` frames.
  - Never steal keyboard focus on auto-pop (`orderFrontRegardless()`); float via `CommsSidePanelFloat` while live, approving, or lingering, then drop to desktop.
  - One `clickCatcher` outside `Halo`; one composited shell with connector arm overlapping `4 pt` into the rail (no 1 px seam at fractional scales); extend reveal masks by `Reveal.margin` (`14 pt`) so `Raised` shadows aren't clipped.
  - In Combine sinks on `@Published`, always use the handed-over value and hop with `DispatchQueue.main.async` before reading sibling state.
- Preserve Josh's existing 6-section side panel layout (`01`, `VOICE`, `MISSIONS`, `LOG`, `QUICK`, `SYS`) and existing labels.
- Branch from `main`, use conventional commits (`feat:`, `fix:`, `docs:`, `test:`), and never push to `main` or merge without Josh's OK.
- Shell is zsh: use `command grep`, `command ls`, `set -o pipefail`. For backslashes in Swift test literals use raw strings `#"..."#`.
- Verification commands:
  - Tests: `bash tests/run.sh 2>&1 | tail -3` → `all N tests passed`
  - App compile: `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift -o build/ReadyRoom` → no errors
  - Macro grep: `command grep -rnE '@(State|Observable|Bindable|Entry|FocusState)\b|#Preview' Sources tools` → no output

## Review Focus

1. **Left-slot mutual exclusion & handoff:** Opening the Dax ops sub-panel closes `DebriefDisplay` and `TerminalFlyoutWindow`. Clicking `DEBRIEF` on a finished mission row *inside* the ops sub-panel closes the ops sub-panel and opens `DebriefDisplay` cleanly without overlapping windows or dropping `floatsUnfocused`.
2. **Approval sync & zero double-answers:** Approving or denying a Dax or mission `PermissionRequest` from either the ops sub-panel or the side panel clears both immediately; CLI-withdrawn or cancelled requests vanish without calling `agent.answer` twice. Test: `testSyncApprovalsAutoOpensAndClears` (Task 2).
3. **Coalesced multi-mission dispatches:** If Dax launches two away missions in a single turn, `recordMissionDispatch` appends both to the active `.dispatch` panel rather than overwriting the first. Test: `testMultipleDispatchesCoalesce` (Task 2).
4. **Zero focus theft & float/linger accuracy:** Auto-popping on `start_mission` or `show_panel` floats without activating Ready Room, stays floating while any `PermissionRequest` is pending, and drops to desktop after `dax.autoCloseSeconds` once idle (even if `pinned` keeps the panel visible on the desktop). Test: `testOpsPanelFloatAndLingerRules` (Task 2).
5. **Malformed or oversized `show_panel` payloads:** Missing title returns a clear tool error; huge arrays/strings are capped cleanly; unknown tones default to `.normal`. Tests: `testShowPanelCapsAndDefaults`, `testShowPanelRejectsMissingTitle` (Task 3).
6. **Flyout mode (`dax.display == .flyout`):** When the side panel is hidden, the ops sub-panel never appears orphaned at `(0, 0)`.

---

## LCARS Sub-Panel Layout Specification

- **Geometry (`DaxPanelMetrics`):** `width = 520 pt` (unscaled), `connector = 26 pt`, `barHeight = 14 pt`, `gap = 0 pt`, flush left of the COMMS side panel (`maxX == panel.minX`), clamped so `minX >= visible.minX + CommsSidePanelMetrics.right * scale`. Anchored vertically around `sidePanelState.opsAnchorY` (VOICE/MISSIONS seam), using two-phase bar-then-panel grow animation (`growPhases = true`).
- **Dynamic stacked `RSection`s** (only populated sections render, keeping the panel compact and scannable):
  1. **Header (`OPS`, `top: true`, rail `warn` when approval pending else `railTop`):**
     - Bar: `DAX · <CATEGORY>` (`AWAY TEAM DISPATCH`, `APPROVAL REQUIRED`, `STATUS BRIEF`, `OPS RELAY`) with `PIN` and `HIDE ✕` caps.
     - Headline (1–2 lines max) + compact LCARS telemetry chips (`M13 · ACT`, leader name, approval count).
  2. **Approvals (`APPR`, rail `warn` — shown only while `pendingApprovals` is non-empty):**
     - Source badge (`DAX` or `M13 · PRIYA`), queue counter (`1 OF 2`), `ToolLabel.name(q.toolName)`, full wrappable/scrollable `q.fullDetail` (no 1-line middle truncation), and `APPROVE` (`warn`) / `DENY` (`pill`) pills.
  3. **Away Team Dispatch & Mission Roster (`TEAM`, rail `pillNext` — shown when `payload.missionIDs` is non-empty):**
     - Active missions: ID chip, title, leader name, live `WorkingSweep` + `missions.activity[id]`, and `CANCEL` pill.
     - Finished missions: `DONE` / `FAULT` chip, title, `OPEN ↗` link pills, and `DEBRIEF` pill (hands off to `DebriefDisplay`).
  4. **Structured Relay (`INFO`, `bottom: true`, rail `railAtmos` — shown when fields, checklist, items, or links are present):**
     - **2-column Telemetry Readout Grid** (`fields`: uppercase dim label + colored value).
     - **Interactive LCARS Checklist** (`checklist`: rounded-square tick boxes matching `DebriefViews.flagRow`, calling `daxPanel.toggleCheck(id:)`).
     - **Tagged List** (`items`: compact status tag chip + 1-line scannable text).
     - **Action / Link Strip** (`links`: `TodoPill` chips opening `https://` in browser, `/path` in Finder, or `mission:<ID>` in `DebriefDisplay`).

---

### Task 1: Data Models & Pure Geometry (Foundation-only)

**Files:**
- Create: `Sources/DaxPanelModels.swift`
- Modify: `Sources/CommsSidePanelGeometry.swift` (`DaxPanelMetrics`)
- Modify: `tests/run.sh`, `tests/main.swift`
- Create: `tests/DaxPanelModelsTests.swift`
- Modify: `tests/CommsSidePanelGeometryTests.swift`

**Interfaces:**
- Produces in `Sources/DaxPanelModels.swift`:
  - `enum DaxPanelKind: String, Codable, Equatable { case dispatch, approval, brief, status }` with `var barTitle: String` (`AWAY TEAM DISPATCH`, `APPROVAL REQUIRED`, `STATUS BRIEF`, `OPS RELAY`).
  - `enum DaxPanelTone: String, Codable, Equatable { case normal, accent, info, warn, alert, dim }` with `static func parse(_ raw: String?) -> DaxPanelTone` (defaults to `.normal`).
  - `struct DaxPanelField: Codable, Equatable { let label: String; let value: String; let tone: DaxPanelTone }`
  - `struct DaxPanelCheckItem: Codable, Equatable, Identifiable { let id: String; let text: String; var checked: Bool; let detail: String? }`
  - `struct DaxPanelListItem: Codable, Equatable, Identifiable { let id: String; let tag: String?; let text: String; let tone: DaxPanelTone }`
  - `struct DaxPanelLink: Codable, Equatable { let label: String; let target: String }`
  - `struct DaxPanelPayload: Codable, Equatable`:
    - Limits: `titleLimit = 60`, `subtitleLimit = 100`, `maxFields = 8`, `maxChecklist = 12`, `maxItems = 12`, `maxLinks = 6`, `maxMissions = 8`.
    - `let id: String`, `var kind: DaxPanelKind`, `var title: String`, `var subtitle: String?`, `var missionIDs: [String]`, `var fields: [DaxPanelField]`, `var checklist: [DaxPanelCheckItem]`, `var items: [DaxPanelListItem]`, `var links: [DaxPanelLink]`, `let createdAt: Date`.
    - `static func sanitized(...) -> DaxPanelPayload` applying all caps and trimming whitespace.
- Produces in `Sources/CommsSidePanelGeometry.swift`:
  - `enum DaxPanelMetrics`: `width: CGFloat = 520`, `connector: CGFloat = 26`, `barHeight: CGFloat = 14`, `gap: CGFloat = 0`, `windowWidth`, `frame(panel:visible:scale:)`, delegating vertical placement/connector math to `DebriefMetrics.panelTop` and `DebriefMetrics.connectorPlacement`.

- [ ] **Step 1: Write failing tests** in `tests/DaxPanelModelsTests.swift` and `tests/CommsSidePanelGeometryTests.swift`:
  - `testPayloadSanitizesCapsAndTrims` (title > 60 chars truncated, > 12 checklist items capped, unknown tone → `.normal`).
  - `testPayloadRoundTrip` (JSON encode/decode).
  - `testDaxPanelSitsLeftOfSidePanel` (`maxX == panel.minX`, `width == 546` at scale 1).
  - `testDaxPanelNeverCoversSidePanel` (narrow 800 pt screen clamps width to fit between left margin and `panel.minX`).
  - `testDaxPanelScales` (`scale = 1.25`).
- [ ] **Step 2: Run `bash tests/run.sh 2>&1 | tail -3`** to confirm failure.
- [ ] **Step 3: Implement** `Sources/DaxPanelModels.swift` and `DaxPanelMetrics` in `Sources/CommsSidePanelGeometry.swift`. Add `Sources/DaxPanelModels.swift` to `tests/run.sh`, and register `daxPanelModelsTests` via a `let daxPanelTests = ...` group in `tests/main.swift`.
- [ ] **Step 4: Run `bash tests/run.sh 2>&1 | tail -3`** → `all N tests passed`.
- [ ] **Step 5: Commit** `feat: add Dax ops panel models and left-popout geometry`.

---

### Task 2: `DaxPanelModel`, Unified Approvals & Float Rules

**Files:**
- Create: `Sources/DaxPanelModel.swift`
- Modify: `Sources/CommsSidePanelFloat.swift` (`opsPanelFloats`, `opsPanelStartsLinger`)
- Modify: `tests/run.sh`, `tests/main.swift`
- Create: `tests/DaxPanelModelTests.swift`
- Modify: `tests/CommsSupportTests.swift`

**Interfaces:**
- Consumes: `DaxPanelModels` (Task 1), `PermissionRequest` (`ClaudeControl.swift`), `AwayMission` (`AwayMission.swift`).
- Produces:
  - `enum PendingApprovalSource: Equatable { case dax; case mission(id: String, leader: String?) }`
  - `struct PendingApprovalItem: Identifiable, Equatable { let id: String; let source: PendingApprovalSource; let request: PermissionRequest }` (`id` derived from source + `request.requestID`).
  - `@MainActor final class DaxPanelModel: ObservableObject`:
    - `@Published private(set) var isOpen = false`
    - `@Published private(set) var payload: DaxPanelPayload?`
    - `@Published var pinned = false`
    - `@Published private(set) var pendingApprovals: [PendingApprovalItem] = []`
    - `var hasContent: Bool { payload != nil || !pendingApprovals.isEmpty }`
    - `var hasPendingApprovals: Bool { !pendingApprovals.isEmpty }`
    - `var onOpened: (() -> Void)?` (used by `CommsController` to close Debrief/Terminal).
    - `func present(_ payload: DaxPanelPayload)`: replaces `payload`, sets `isOpen = true`, calls `onOpened?()`.
    - `func recordMissionDispatch(id: String, title: String, description: String, leader: String?, checklist: [String], now: Date = Date())`: if `isOpen` and current `payload?.kind == .dispatch` and `now.timeIntervalSince(payload.createdAt) < 30`, appends `id` (deduped) and new checklist items to the active dispatch confirmation; otherwise creates a fresh `.dispatch` payload and calls `present(...)`.
    - `func toggleCheck(id: String)`: toggles `checked` on the matching `DaxPanelCheckItem` (ignores unknown IDs).
    - `func syncApprovals(dax: PermissionRequest?, missions: [AwayMission], questions: [String: [PermissionRequest]])`: rebuilds `pendingApprovals` (Dax first, then missions in card order); if a previously unseen approval ID appears, sets `isOpen = true` and calls `onOpened?()`.
    - `func close()`: sets `isOpen = false`, `pinned = false` (retains `payload` so Josh can reopen via the sidebar pill).
    - `func reopen()`: if `hasContent`, sets `isOpen = true`, calls `onOpened?()`.
    - `func clear()`: clears `payload`, sets `isOpen = false`, `pinned = false`.
    - `func stage(payload: DaxPanelPayload?, approvals: [PendingApprovalItem] = [], open: Bool = true, pinned: Bool = false)`: for offline renders in `tools/comms`.
  - In `Sources/CommsSidePanelFloat.swift`:
    - `static func opsPanelFloats(isOpen: Bool, hasPendingApprovals: Bool, lingerUntil: Date?, now: Date) -> Bool`: false when `!isOpen`; true while `hasPendingApprovals`; else `lingerUntil.map { now < $0 } ?? false`.
    - `static func opsPanelStartsLinger(wasOpen: Bool, isOpen: Bool, hadApprovals: Bool, hasApprovals: Bool, payloadChanged: Bool) -> Bool`: true when `isOpen && !hasApprovals && (!wasOpen || hadApprovals || payloadChanged)`.

- [ ] **Step 1: Write failing tests** in `tests/DaxPanelModelTests.swift` and `tests/CommsSupportTests.swift`:
  - `testPresentOpensAndNotifies`
  - `testMultipleDispatchesCoalesce` (two `recordMissionDispatch` calls within 30 s merge `missionIDs` and checklist items; a call after 30 s replaces with a new dispatch card).
  - `testToggleCheckFlipsAndIgnoresUnknown`
  - `testSyncApprovalsAutoOpensAndClears` (new Dax or mission approval opens panel; approving removes it without re-triggering open; unrelated re-sync with same ID doesn't reopen a manually closed panel).
  - `testCloseKeepsPayloadForReopen`
  - `testOpsPanelFloatAndLingerRules` (floats while approval pending; starts linger when panel opens idle, when approval resolves, or when payload updates; drops after deadline even if `pinned` keeps it open on desktop).
- [ ] **Step 2: Run `bash tests/run.sh 2>&1 | tail -3`** to confirm failure.
- [ ] **Step 3: Implement** `Sources/DaxPanelModel.swift` and `CommsSidePanelFloat.swift` additions; add `DaxPanelModel.swift` to `tests/run.sh` and register `daxPanelModelTests` in `tests/main.swift`.
- [ ] **Step 4: Run `bash tests/run.sh 2>&1 | tail -3`** → `all N tests passed`.
- [ ] **Step 5: Commit** `feat: add DaxPanelModel for dispatch confirmations, relays and unified approvals`.

---

### Task 3: MCP Tool (`show_panel`), `start_mission.checklist` & Voice Prompt Rules

**Files:**
- Modify: `Sources/MissionTools.swift` (add `show_panel` tool; add optional `checklist` array to `start_mission`; accept optional `panel: DaxPanelModel?` in `callDax`)
- Modify: `Sources/MissionServer.swift` (hold weak/retained reference to `DaxPanelModel` and pass it into `MissionTools.callDax`)
- Modify: `Sources/ClaudeRunner.swift` (add `"show_panel"` to `missionTools`; update `spokenStyle` and `missionGuide`)
- Modify: `tests/MissionToolsTests.swift`

**Interfaces:**
- `MissionTools.dax` gains:
  - `start_mission`: adds optional `checklist` (`arrays: ["checklist": "3-6 short scope items the team is checking, shown on Josh's dispatch confirmation panel"]`)—not required, so existing callers stay compatible. On `.running` or `.queued`, calls `panel?.recordMissionDispatch(id:title:description:leader:checklist:now:)`.
  - `show_panel`:
    - Required: `kind` (`dispatch` | `brief` | `status` | `approval`), `title`.
    - Optional: `subtitle`, `mission_ids` (`[String]`), `fields` (`[{label, value, tone?}]`), `checklist` (`[{text, checked?, detail?}]`), `items` (`[{tag?, text, tone?}]`), `links` (`[{label, target}]`).
    - Parses & sanitizes into `DaxPanelPayload`, calls `panel?.present(payload)`, returns `{"status":"shown","title":"..."}`.
- `ClaudeRunner.missionTools` includes `"show_panel"` → `mcp__ready-room__show_panel`.
- `ClaudeRunner.missionGuide` & `ClaudeRunner.spokenStyle` updates (built from parts, no long `+` chain):
  - When calling `start_mission`, pass 3–6 concise scope items in `checklist` (sources, questions, dates to verify). Ready Room automatically pops out the dispatch confirmation panel, so speak **at most one short sentence** (e.g., *"Team's away on M13—details on your display."*). Never read the brief, source list, or file paths aloud.
  - When relaying multi-item updates (such as several finished missions, account status, checklists, or links), call `show_panel` with scannable fields/checklists/lists/links and speak one short pointer sentence instead of reading the items aloud.
  - Do not call `show_panel` for trivial one-sentence answers (time, weather, simple yes/no).

- [ ] **Step 1: Write failing tests** in `tests/MissionToolsTests.swift`:
  - `testStartMissionTriggersDispatchConfirmationWithChecklist`
  - `testShowPanelPresentsStructuredPayload` (fields, checklist, items, links, mission_ids)
  - `testShowPanelCapsAndDefaults` (over-limit arrays capped, unknown tone → `.normal`, unknown kind → `.brief`)
  - `testShowPanelRejectsMissingTitle` (returns `isError == true`)
  - Verify `ClaudeRunner.arguments` includes `mcp__ready-room__show_panel` in `--allowedTools`.
- [ ] **Step 2: Run `bash tests/run.sh 2>&1 | tail -3`** to confirm failure.
- [ ] **Step 3: Implement** `MissionTools.swift`, `MissionServer.swift`, and `ClaudeRunner.swift` updates.
- [ ] **Step 4: Run `bash tests/run.sh 2>&1 | tail -3` and full `swiftc` compile** → pass cleanly.
- [ ] **Step 5: Commit** `feat: add show_panel MCP tool, start_mission checklist, and concise voice rules`.

---

### Task 4: LCARS Sub-Panel Views (`DaxPanelViews.swift`) & Sidebar Anchor

**Files:**
- Create: `Sources/DaxPanelViews.swift`
- Modify: `Sources/CommsSidePanel.swift` (add `@Published var opsAnchorY: CGFloat? = nil` on `CommsSidePanelState`)
- Modify: `Sources/CommsSidePanelViews.swift` (report `OpsAnchorKey` from `CommsVoiceSection`; add compact `OPS` pill in `QuickAccessButtons` when `daxPanel.hasContent` so Josh can reopen a dismissed panel)

**Interfaces:**
- `struct DaxPanelRoot: View`:
  - Observed objects: `model: Model`, `daxPanel: DaxPanelModel`, `missions: MissionControl`, `state: CommsSidePanelState`, `sidePanelState: CommsSidePanelState`.
  - Callbacks: `onApproveDax`, `onDenyDax`, `onApproveMission`, `onDenyMission`, `onCancelMission`, `onOpenDebrief`.
  - Dual-layer glass support (`var layer = GlassLayer.inline`): `.underlay` renders `PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40, railOnRight: true)`; `.content` renders stacked `RSection`s with one `clickCatcher` per section outside `Halo`, 4 pt connector overlap into the matching right-side rail, and two-phase `Grow` mask (`Reveal.margin` padding) driven by `state.phase`.
- **Visual components in `DaxPanelViews.swift`:**
  - `DaxPanelHeaderSection`: `OPS` rail (`warn` if approvals pending, else `railTop`), bar caps `PIN` (`daxPanel.pinned.toggle()`) and `HIDE ✕` (`daxPanel.close()`), headline, subtitle, telemetry pills.
  - `DaxPanelApprovalsSection`: `APPR` rail (`warn`), shows active approval (`pendingApprovals.first`), queue badge (`1 OF N`), source chip (`DAX` or `M13 · PRIYA`), `ToolLabel.name`, scrollable/wrappable `fullDetail` box (max height ~120 pt so long commands never blow out the panel), `APPROVE` / `DENY` pills.
  - `DaxPanelMissionsSection`: `TEAM` rail (`pillNext`), live rows for `payload.missionIDs` looked up in `missions.missions`:
    - Live card: status chip, title, leader badge, `WorkingSweep` + `missions.activity[id]`, `CANCEL` pill.
    - Finished card: status chip, title, link pills (`OPEN ↗`), and `DEBRIEF` pill (`onOpenDebrief(id)`).
  - `DaxPanelBodySection`: `INFO` rail (`railAtmos`, `bottom: true`), scrollable container holding:
    - 2-column `fields` readout grid (`Grid` or 2-column `VStack`/`HStack` pairs).
    - `checklist` rows with rounded-square LCARS checkboxes (`daxPanel.toggleCheck(id:)`).
    - `items` tagged rows (`tag` pill + concise text).
    - `links` horizontal `TodoPill` strip (URL → `NSWorkspace.shared.open`, path → `activateFileViewerSelecting`, `mission:<ID>` → `onOpenDebrief`).

- [ ] **Step 1: Implement** `Sources/DaxPanelViews.swift` and update `CommsSidePanel.swift` + `CommsSidePanelViews.swift` (zero SwiftUI macros).
- [ ] **Step 2: Run full `swiftc` compile and macro grep** (`command grep -rnE '@(State|Observable|Bindable|Entry|FocusState)\b|#Preview' Sources tools`).
- [ ] **Step 3: Run `bash tests/run.sh 2>&1 | tail -3`** → `all N tests passed`.
- [ ] **Step 4: Commit** `feat: build LCARS Dax ops and approvals sub-panel views`.

---

### Task 5: `CommsController` Wiring, Mutual Exclusion & Float Coordination

**Files:**
- Modify: `Sources/CommsController.swift`

**Wiring:**
- Instantiate `let daxPanel = DaxPanelModel()`, `private let daxPanelState = CommsSidePanelState()`, `private var daxPanelWindow: CommsSidePanelWindow?`.
- Pass `daxPanel` to `MissionServer(control: missions, panel: daxPanel)`.
- Build `daxPanelWindow` in `attach(host:)` using `CommsSidePanelWindow` (`growPhases = true`, `width: DaxPanelMetrics.windowWidth`, `frame:` via `DaxPanelMetrics.frame(panel:visible:scale:)`, `onCancel = { [weak daxPanel] in daxPanel?.close() }`).
- **Mutual exclusion:**
  - `daxPanel.onOpened = { [weak self] in self?.debrief.close(); self?.closeTerminal() }`.
  - In `syncDebrief(openID:)` when `openID != nil` and in `openTerminal()`, call `daxPanel.close()`.
  - In `syncSurfaces(open:)` when `!sidePanelShown`, call `daxPanel.close()` and hide `daxPanelWindow`.
  - In `apply(_ cfg:)` when `!cfg.enabled`, call `daxPanel.clear()`.
- **Approval sync:** Subscribe to `comms.$state`, `missions.$missions`, and `missions.$questions` (reading the published value + `DispatchQueue.main.async`) and forward to `daxPanel.syncApprovals(...)`.
- **Float & linger:** Track `opsFloatOpen`, `opsHadApprovals`, `opsPayloadID`, `opsLingerUntil`, `opsLingerWork`. Update `applyFloat()` so `pairFloats` includes `opsFloats || daxPanelState.focused` and applies `pairFloats` to `sidePanel`, `debriefWindow`, and `daxPanelWindow`.
- **Global hotkey:** Keep `⌃⌥D` routed to Dax (unless `debrief.openID != nil`), so Josh can immediately speak a follow-up while looking at the dispatch confirmation panel.

- [ ] **Step 1: Wire** `daxPanel`, `daxPanelWindow`, approval sinks, mutual exclusion, and float/linger into `Sources/CommsController.swift`.
- [ ] **Step 2: Run `bash tests/run.sh 2>&1 | tail -3`, full `swiftc` compile, and macro grep.**
- [ ] **Step 3: Commit** `feat: wire Dax ops sub-panel into CommsController with mutual exclusion and float`.

---

### Task 6: Offline Renders, Visual Polish & Docs

**Files:**
- Modify: `tools/comms/main.swift`, `tools/comms/README.md`
- Modify: `README.md` (COMMS section: Dax Ops/Approvals sub-panel, dispatch confirmations, `show_panel`, concise voice mode)

**Render Scenes to Add (`tools/comms/main.swift`):**
1. **`ops-dispatch.png`:** Side panel + Dax ops sub-panel open for the Netflix M13 dispatch confirmation (`ACT` + `WorkingSweep` + 4 scope checkboxes, 1 ticked) plus the 4 finished prep missions (`Shopify`, `RV Tech`, `SpaceX`, `Block`) with compact `DEBRIEF` / `OPEN ↗` pills.
2. **`ops-approval.png`:** Side panel + Dax ops sub-panel with amber `APPR` rail, `1 OF 2` queue badge, full multi-line tool command detail, and `APPROVE` / `DENY` pills.
3. **`ops-brief.png`:** Side panel + Dax ops sub-panel showing a structured status brief (2-column telemetry fields, tagged list items, checkboxes, link pills, `PIN` active).

- [ ] **Step 1: Add the 3 scenes** to `tools/comms/main.swift` using `daxPanel.stage(...)`.
- [ ] **Step 2: Build and render:**
  ```bash
  mkdir -p build/comms-renders
  swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom \
    $(find Sources -name '*.swift' ! -name main.swift) tools/comms/main.swift -o build/comms
  build/comms Resources/Fonts build/comms-renders
  ```
- [ ] **Step 3: Crop each PNG with `sips` and inspect visually:** check flush left alignment, connector arm overlap (no seam), `Raised` shadow clearance, checkbox legibility, and overflow scrolling. Fix anything off and re-render.
- [ ] **Step 4: Update `README.md` and `tools/comms/README.md`.**
- [ ] **Step 5: Commit** `docs: add Dax ops panel offline renders and README notes`.

---

## After the Last Task

1. Run full verification: `bash tests/run.sh`, full `swiftc -O` app compile, and macro grep.
2. Push feature branch (e.g., `feat/dax-ops-panel`) and open a PR against `main` only with Josh's OK.
3. After Josh approves installing (`./install.sh </dev/null`), verify live on screen:
   - Ask Dax to launch an away mission → verify she speaks 1 short sentence, sub-panel pops out left without stealing focus from another app, scope checkboxes toggle cleanly, and panel drops to desktop after `dax.autoCloseSeconds`.
   - Trigger a tool permission request (Dax or away mission) → verify amber `APPR` section surfaces full details and `APPROVE`/`DENY` syncs with the side panel.
   - Click `DEBRIEF` on a finished mission row inside the ops sub-panel → verify clean handoff to `DebriefDisplay`.
   - Click `TUI` → verify clean handoff to `TerminalFlyoutWindow`.
