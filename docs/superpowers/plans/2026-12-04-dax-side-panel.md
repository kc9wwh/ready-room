# COMMS side panel and voice visualizers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let Dax appear either in today's flyout or in a dedicated right-edge LCARS side panel. Either is chosen with `dax.display`, and the voice visualizer (ring, bloom, ripple field or signal trace) with `dax.visualizer`. Both settings are reachable from the menu bar.

**Architecture:**
- **Pure logic, testable in `tests/run.sh`:**
  - the config keys and an in-place config writer;
  - mission status and channel stats on `CommsModel`;
  - panel-mode lifecycle rules;
  - all visualizer math (`VizSignal`);
  - the side panel geometry.
- **AppKit and SwiftUI, checked with offline renders and by hand:**
  - a new right-edge window, `CommsSidePanelWindow`;
  - a mirrored LCARS section, `RSection`;
  - four `Canvas` visualizers, fed by one `VizDriver` that runs a 30 fps timer only while something animates.

**Tech Stack:** Swift 5 mode, SwiftUI and AppKit on macOS 14+, a single `swiftc` build, no packages. Tests are the harness in `tests/main.swift`, built by `tests/run.sh`.

**Spec:** `docs/superpowers/specs/2026-12-04-dax-side-panel-design.md`. Read it alongside this plan; the visualizer numbers live there.

## Global Constraints

- **Build.** No third-party code. It builds with the command-line tools only (`install.sh`, CI).
- **No SwiftUI macros.** CI rejects `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState` and `#Preview`. Use `ObservableObject` with `@Published`, and reference-type state.
- **Overlay windows** follow `.claude/skills/lcars-overlay-windows/SKILL.md`:
  - borderless, non-activating, at `desktopOverlayLevel`, using `FirstClickHostingView`;
  - float only while focused;
  - masks inside one window, never an animated window frame.
- **Focus.** Opening the side panel or the flyout never takes the keyboard. Only a click does.
- **When hidden,** the side panel window is ordered out.
- **Standby doesn't animate.** No timer runs while Dax is in standby, approval or error, or while no surface is showing a visualizer.
- **Combine sinks.** `@Published` fires before the value is stored, so sinks use the value handed to them, as the existing COMMS code does.
- **Renders and tests** use scratch files only. Never write `~/.config/ready-room/`, never call `model.start()` in a render, and never modify `~/repos/dax`, `~/.voicemode` or `~/.claude/settings.json`.
- **The repo is public:** no private data in fixtures, renders or docs.
- **Commits** use conventional messages ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)` and says "Part of #4".
- **Files** stay under about 400 lines each.

## Review Focus

1. **Switching display mode mid-turn.** The turn keeps running, and a question awaiting APPROVE or DENY stays on the new surface. Test in Task 3.
2. **Hand-formatted config.** The writer must handle one-line JSON, `"display": null`, a top-level key with the same name, and the key's text inside a string value. In each case it changes only the `dax` key. Test in Task 1.
3. **A short screen or a large `scale`.** The panel frame stays inside `visibleFrame`. Test in Task 7.
4. **Requests with newlines or very long text.** The mission title is one line. Test in Task 2.
5. **Ending a turn before any request is recorded** (still transcribing). No mission row appears. Test in Task 2.

---

### Task 1: Config keys and the in-place `dax` writer

**Files:**
- Modify: `Sources/DaxConfig.swift`: the enums, three fields and `settingKey`.
- Modify: `Sources/Config.swift`: `AppConfig.setDax`, next to `setTheme` (around line 119).
- Create: `tests/DaxDisplayTests.swift`.
- Modify: `tests/main.swift`: add `daxDisplayTests` to `allTests`.
- Modify: `README.md`: three rows in the `dax` key table (around line 97).
- Modify: `Resources/config.example.json`: add the three keys to the `dax` block.

**Interfaces:**
- **Produces:**
  ```swift
  enum DaxDisplay: String, CaseIterable { case flyout, panel }
  enum DaxVisualizerKind: String, CaseIterable {
      case ring, bloom, mesh, scope
      var menuTitle: String   // "Sensor Ring", "Bloom", "Ripple Field", "Signal Trace"
  }
  // DaxConfig
  var display: DaxDisplay = .flyout
  var visualizer: DaxVisualizerKind = .ring
  var visualizerInFlyout = true
  /// The config text with `dax.<key>` set to `literal` (JSON text: "\"panel\"", "true"), or nil if there's no `dax` object.
  static func settingKey(_ key: String, to literal: String, in text: String) -> String?
  // AppConfig (Config.swift)
  static func setDax(_ key: String, _ literal: String)   // reads config.json, applies settingKey, writes atomically
  ```

- [ ] **Step 0: Set up the branch**

Use superpowers:using-git-worktrees to create branch `claude/dax-side-panel`, cut from the tip of `claude/comms-push-to-talk-b9dd7d` (PR #5), in its own worktree. Don't build in the phase 1 worktree; another session works there.

- [ ] **Step 1: Write the failing tests** in `tests/DaxDisplayTests.swift`

```swift
let daxDisplayTests: [(String, () throws -> Void)] = [
    ("testDisplayKeysDefault", testDisplayKeysDefault),
    ("testDisplayKeysParse", testDisplayKeysParse),
    ("testSettingKeyReplaces", testSettingKeyReplaces),
    ("testSettingKeyInserts", testSettingKeyInserts),
    ("testSettingKeyOnlyTouchesDax", testSettingKeyOnlyTouchesDax),
    ("testSettingKeyNeedsDaxBlock", testSettingKeyNeedsDaxBlock),
]

func testDisplayKeysDefault() {
    let d = DaxConfig(json: [:])
    check(d.display == .flyout && d.visualizer == .ring && d.visualizerInFlyout, "defaults \(d)")
}

func testDisplayKeysParse() {
    let d = DaxConfig(json: ["display": "panel", "visualizer": "mesh", "visualizerInFlyout": false])
    check(d.display == .panel && d.visualizer == .mesh && !d.visualizerInFlyout, "parsed \(d)")
    let loose = DaxConfig(json: ["display": " Panel ", "visualizer": "RING"])
    check(loose.display == .panel && loose.visualizer == .ring, "case and spaces \(loose)")
    let bad = DaxConfig(json: ["display": "window", "visualizer": 3, "visualizerInFlyout": "yes"])
    check(bad.display == .flyout && bad.visualizer == .ring && bad.visualizerInFlyout, "bad values \(bad)")
}

func testSettingKeyReplaces() {
    let text = "{\n  \"theme\": \"titan\",\n  \"dax\": {\n    \"enabled\": true,\n    \"display\": \"flyout\",\n    \"name\": \"DAX\"\n  }\n}\n"
    let want = "{\n  \"theme\": \"titan\",\n  \"dax\": {\n    \"enabled\": true,\n    \"display\": \"panel\",\n    \"name\": \"DAX\"\n  }\n}\n"
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: text) == want, "replace")
}

func testSettingKeyInserts() {
    let text = "{\n  \"dax\": {\n    \"enabled\": true\n  }\n}\n"
    let want = "{\n  \"dax\": {\n    \"visualizer\": \"bloom\",\n    \"enabled\": true\n  }\n}\n"
    check(DaxConfig.settingKey("visualizer", to: "\"bloom\"", in: text) == want, "insert multi-line")
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: "{\"dax\": {}}") == "{\"dax\": {\"display\": \"panel\"}}", "insert empty")
}

func testSettingKeyOnlyTouchesDax() {
    let oneLine = "{\"display\": \"x\", \"dax\": {\"display\": null, \"enabled\": true}}"
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: oneLine)
          == "{\"display\": \"x\", \"dax\": {\"display\": \"panel\", \"enabled\": true}}", "one line, null, top-level twin")
    let inString = "{\"dax\": {\"name\": \"\\\"display\\\": 1\", \"enabled\": true}}"
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: inString)
          == "{\"dax\": {\"display\": \"panel\", \"name\": \"\\\"display\\\": 1\", \"enabled\": true}}", "key text inside a string")
    let nested = "{\"dax\": {\"extra\": {\"display\": 1}, \"display\": true}}"
    check(DaxConfig.settingKey("display", to: "false", in: nested)
          == "{\"dax\": {\"extra\": {\"display\": 1}, \"display\": false}}", "deeper key left alone")
}

func testSettingKeyNeedsDaxBlock() {
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: "{\"theme\": \"titan\"}") == nil, "no dax block")
    check(DaxConfig.settingKey("display", to: "\"panel\"", in: "not json") == nil, "not an object")
}
```

- [ ] **Step 2: Run the tests to make sure they fail**

Run: `tests/run.sh`
Expected: it fails to compile, because `DaxDisplay`, `display` and `settingKey` aren't defined yet.

- [ ] **Step 3: Implement the enums, the fields and their parsing** in `DaxConfig.init(json:)`

Lowercase and trim the strings before matching. Any non-matching value keeps the default. Read `visualizerInFlyout` only as a `Bool`.

- [ ] **Step 4: Implement `settingKey(_:to:in:)`**

Write a single forward scanner that tracks whether it's inside a string (honouring `\` escapes) and the `{`/`[` depth. Steps:

1. Find the key `"dax"` at depth 1 whose value starts with `{`.
2. Inside that object, look for `"<key>"` at depth 2. If it's there, replace its value span (a string, a number, a literal, or a balanced object or array) with `literal`.
3. If it isn't there, insert the key right after the object's `{`:
   - when the first existing key follows a newline, insert `\n` + that line's leading whitespace + `"<key>": <literal>,`;
   - when the first key is on the same line, insert `"<key>": <literal>, `;
   - when the object is empty, insert `"<key>": <literal>`.

Return nil when there's no `dax` object.

- [ ] **Step 5: Implement `AppConfig.setDax(_:_:)`**

Read `url`. If `settingKey` returns nil, return without writing. Otherwise write atomically, as `setTheme` does.

- [ ] **Step 6: Run the tests to make sure they pass**

Run: `tests/run.sh`
Expected: `all N tests passed`.

- [ ] **Step 7: Document the keys**

- **README `dax` table:** `display` (`flyout`): "Where Dax appears: `flyout` grows out of the COMMS row; `panel` is a side panel on the right edge." `visualizer` (`ring`): "`ring`, `bloom`, `mesh` or `scope`." `visualizerInFlyout` (`true`): "The flyout uses the visualizer instead of bars."
- **`Resources/config.example.json`:** add the same three keys with their defaults.

- [ ] **Step 8: Commit**

```bash
git add Sources/DaxConfig.swift Sources/Config.swift tests/DaxDisplayTests.swift tests/main.swift README.md Resources/config.example.json
git commit -m "feat: dax.display, dax.visualizer and an in-place dax config writer"
```

---

### Task 2: Mission status and channel stats

**Files:**
- Modify: `Sources/CommsModel.swift`: `CommsExchange`, `runTurn`, `showNextQuestion`, `fail`, `close` and `newConversation`.
- Modify: `tests/CommsModelTests.swift`: new tests, plus `CommsRig.init(autoClose:display:)` and a `FakePlayer.holdFinish` flag.

**Interfaces:**
- **Produces:**
  ```swift
  enum MissionStatus: Equatable {
      case active, waiting, done, denied, fault, ended
      var code: String        // "ACT", "WAIT", "DONE", "DENIED", "FAULT", "ENDED"
      var isFinished: Bool    // done, denied, fault, ended
  }
  struct CommsExchange { let id: Int; let you: String; var dax: String?; var status: MissionStatus = .active }
  // CommsModel
  @Published private(set) var channelOpened: Date?   // the first exchange of this conversation; nil after newConversation
  @Published private(set) var exchangeCount = 0      // every exchange this conversation, not capped by historyLimit
  /// One line: runs of whitespace (newlines included) become one space, trimmed.
  func missionTitle(_ said: String) -> String        // a free function in CommsModel.swift
  ```
- **The status rules** (from the spec's MISSIONS table) apply to the exchange of the turn in flight. Track it with `private var currentExchange: Int?`.
  - **Created:** `.active`.
  - **Awaiting approval:** `.waiting`, then back to `.active` when the question is answered.
  - **The turn ends:** `.done`, or `.denied` when denials remain.
  - **`fail` after the exchange exists:** `.fault`.
  - **`close()` (and Task 3's `endTurn()`) mid-turn:** `.done` if `dax != nil`, otherwise `.ended`.
  - **No exchange yet** (still transcribing): nothing changes.

- [ ] **Step 1: Write the failing tests**

Add `init(autoClose: Double = 0, display: DaxDisplay = .flyout)` to `CommsRig`; it sets `cfg.display`. Add `var holdFinish = false` to `FakePlayer`. When it's set, `finish` stores `done` instead of calling it, so a turn stays in `.speaking`. `stop()` calls any stored `done` and clears it. Register the tests in `commsModelTests`.

```swift
func testMissionDoneAndCounts() {
    onMain {
        let rig = CommsRig()
        rig.talk()
        check(spin { rig.model.state == .standby && !rig.speech.spoken.isEmpty }, "turn \(rig.model.state)")
        check(rig.model.exchanges.last?.status == .done, "status \(String(describing: rig.model.exchanges.last?.status))")
        check(rig.model.exchangeCount == 1 && rig.model.channelOpened == at(2026, 12, 4, 14, 22), "stats")
        rig.model.newConversation()
        check(rig.model.exchangeCount == 0 && rig.model.channelOpened == nil, "stats survived new conversation")
    }
}

func testMissionWaitsThenFinishes() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1")]
        rig.agent.turns = [turn("Written.")]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting \(rig.model.state)")
        check(rig.model.exchanges.last?.status == .waiting, "not waiting")
        rig.model.approve()
        check(spin { rig.model.state == .standby }, "turn \(rig.model.state)")
        check(rig.model.exchanges.last?.status == .done, "not done")
    }
}

func testMissionDeniedAndFault() {
    onMain {
        let rig = CommsRig()
        let denial = PermissionDenial(toolName: "mcp__slack__send_message", toolUseID: "t", detail: nil)
        rig.agent.turns = [turn("I need your OK.", denials: [denial]), turn("Credit balance too low", isError: true, turns: 1)]
        rig.talk()
        check(spin { if case .needsApproval = rig.model.state { return true }; return false }, "state \(rig.model.state)")
        check(rig.model.exchanges.last?.status == .denied, "not denied")
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "state \(rig.model.state)")
        check(rig.model.exchanges.last?.status == .fault, "not fault")
    }
}

func testMissionEndedOrDoneOnClose() {
    onMain {
        let rig = CommsRig()
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "turn \(rig.model.state)")
        rig.model.close()
        check(rig.model.exchanges.last?.status == .ended, "closed mid-work not ended")

        rig.agent.hang = false
        rig.agent.turns = [turn("On it.")]
        rig.player.holdFinish = true
        rig.talk()
        check(spin { rig.model.state == .speaking }, "not speaking \(rig.model.state)")
        rig.model.close()
        check(rig.model.exchanges.last?.status == .done, "closed mid-speech not done")
    }
}

func testNoMissionBeforeTranscript() {
    onMain {
        let rig = CommsRig()
        rig.speech.transcript = ""
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "state \(rig.model.state)")
        check(rig.model.exchanges.isEmpty && rig.model.exchangeCount == 0, "a row for nothing said")
    }
}

func testMissionTitleIsOneLine() {
    check(missionTitle("  Draft a reply\n\nto Sam\t about   the RFC  ") == "Draft a reply to Sam about the RFC", "title")
}
```

- [ ] **Step 2: Run the tests to make sure they fail**

Run: `tests/run.sh`
Expected: it fails to compile, because `MissionStatus`, `status`, `exchangeCount`, `channelOpened` and `missionTitle` don't exist yet.

- [ ] **Step 3: Implement the status rules and the stats**

Implement `MissionStatus`, `status`, `currentExchange`, `exchangeCount`, `channelOpened` and `missionTitle`, following the rules above. Set `channelOpened` from `now()` when `exchangeCount` goes from 0 to 1. `newConversation()` resets both.

- [ ] **Step 4: Run the tests to make sure they pass**

Run: `tests/run.sh`
Expected: `all N tests passed`. The existing COMMS tests still pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/CommsModel.swift tests/CommsModelTests.swift
git commit -m "feat: track each COMMS request as a mission with a status"
```

---

### Task 3: Panel-mode lifecycle, END, MUTE and switching

**Files:**
- Modify: `Sources/CommsModel.swift`.
- Modify: `tests/CommsModelTests.swift`.

**Interfaces:**
- **Consumes:** `DaxConfig.display` (Task 1), and `MissionStatus` and `currentExchange` (Task 2).
- **Produces:**
  ```swift
  // CommsModel
  @Published var muted = false                       // replies are shown, not spoken; resets at launch
  /// END: stops the turn (mic, Claude, her voice; denies what's waiting) and leaves the surface out.
  func endTurn()
  /// DOCK ▸ / ◂ POP OUT: asks the app to write dax.display. The model doesn't write config itself.
  var onSwitchDisplay: ((DaxDisplay) -> Void)?
  func switchDisplay(to display: DaxDisplay)
  var isPanelMode: Bool { config.display == .panel }
  ```
- **The rules:**
  - **`close()`** is `endTurn()` followed by today's put-away: `isOpen = false`, clear `notice`, drop focus.
  - **Auto-close** never runs in panel mode: `scheduleAutoClose()` returns early.
  - **`togglePanel()` in panel mode:** when open, call `hide()`, whether or not a turn is busy. When closed, call `open()`, with no auto-close.
  - **`newConversation()` in panel mode:** `endTurn()`, then clear the session and exchanges, leaving `isOpen` as it was. Flyout mode keeps today's `close()`.
  - **`muted`:** `runTurn` skips the speech chunks and goes straight to the end-of-turn state, with the reply stored.
  - **Changing `config.display` while open** (a `didSet` on `config`):
    - to `.flyout`: `scheduleAutoClose()`;
    - to `.panel`: `cancelAutoClose()`.

    The state, the turn and the pending questions are untouched either way.

- [ ] **Step 1: Write the failing tests** (register them in `commsModelTests`)

```swift
func testPanelModeNeverAutoCloses() {
    onMain {
        let rig = CommsRig(autoClose: 0.05, display: .panel)
        rig.talk()
        check(spin { rig.model.state == .standby && !rig.speech.spoken.isEmpty }, "turn \(rig.model.state)")
        spin(0.2) { false }
        check(rig.model.isOpen, "panel auto-closed")
    }
}

func testPanelToggleHidesAndTurnCarriesOn() {
    onMain {
        let rig = CommsRig(display: .panel)
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "turn \(rig.model.state)")
        rig.model.togglePanel()
        check(!rig.model.isOpen && rig.model.state == .working && !rig.agent.cancelled, "hide ended the turn")
        rig.model.togglePanel()
        check(rig.model.isOpen, "didn't reopen")
    }
}

func testEndTurnKeepsSurfaceOut() {
    onMain {
        let rig = CommsRig(display: .panel)
        rig.agent.asks = [ask("r1")]
        rig.agent.hang = true
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting \(rig.model.state)")
        rig.model.endTurn()
        check(rig.agent.cancelled && rig.agent.answers.first?.allow == false, "turn not ended or question not denied")
        check(rig.model.state == .standby && rig.model.isOpen, "after END: \(rig.model.state) open \(rig.model.isOpen)")
        check(rig.model.exchanges.last?.status == .ended, "END not ENDED")
    }
}

func testMutedReplyIsNotSpoken() {
    onMain {
        let rig = CommsRig()
        rig.model.muted = true
        rig.agent.turns = [turn("Three meetings today.")]
        rig.talk()
        check(spin { rig.model.state == .standby && rig.model.exchanges.last?.dax != nil }, "turn \(rig.model.state)")
        check(rig.speech.spoken.isEmpty, "spoke while muted")
        check(rig.model.exchanges.last?.dax == "Three meetings today." && rig.model.exchanges.last?.status == .done, "reply lost")
    }
}

func testNewConversationInPanelModeStaysOpen() {
    onMain {
        let rig = CommsRig(display: .panel)
        rig.talk()
        check(spin { rig.model.state == .standby && !rig.model.exchanges.isEmpty }, "turn \(rig.model.state)")
        rig.model.newConversation()
        check(rig.model.isOpen && rig.model.exchanges.isEmpty, "panel closed or history kept")
    }
}

func testSwitchingDisplayMidApprovalKeepsQuestion() {
    onMain {
        let rig = CommsRig(autoClose: 0.05, display: .panel)
        rig.agent.asks = [ask("r1")]
        rig.agent.turns = [turn("Done.")]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting \(rig.model.state)")
        var cfg = rig.model.config
        cfg.display = .flyout
        rig.model.config = cfg
        spin(0.2) { false }
        check(awaiting(rig.model)?.requestID == "r1" && rig.model.isOpen, "switch lost the question: \(rig.model.state)")
        rig.model.approve()
        check(spin { rig.model.state == .standby }, "turn \(rig.model.state)")
        check(spin { !rig.model.isOpen }, "flyout mode didn't resume auto-close")
    }
}

func testSwitchDisplayAsksTheApp() {
    onMain {
        let rig = CommsRig()
        var asked: [DaxDisplay] = []
        rig.model.onSwitchDisplay = { asked.append($0) }
        rig.model.switchDisplay(to: .panel)
        check(asked == [.panel], "asked \(asked)")
    }
}
```

- [ ] **Step 2: Run the tests to make sure they fail**

Run: `tests/run.sh`
Expected: it fails to compile, because `endTurn`, `muted`, `switchDisplay` and `onSwitchDisplay` don't exist yet.

- [ ] **Step 3: Implement the rules above**

`close()` must keep passing `testCloseCancelsTurn` and `testCloseWhileAwaitingDenies` unchanged.

- [ ] **Step 4: Run the tests to make sure they pass**

Run: `tests/run.sh`
Expected: `all N tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/CommsModel.swift tests/CommsModelTests.swift
git commit -m "feat: panel-mode lifecycle, END and MUTE for COMMS"
```

---

### Task 4: Visualizer math (`VizSignal`, `VizEngine`)

**Files:**
- Create: `Sources/VizSignal.swift`. It imports Foundation only, including `CGPoint` and `CGSize`.
- Create: `tests/VizSignalTests.swift`.
- Modify: `tests/run.sh`: add `Sources/VizSignal.swift`.
- Modify: `tests/main.swift`: add `vizSignalTests`.

**Interfaces:**
- **Consumes:** `CommsState` (`CommsModel.swift`), `SpectrumAnalyzer.bandCount` (28; use the literal `28` here, since `Spectrum.swift` imports Accelerate, which isn't in `run.sh`), and `DaxVisualizerKind` (Task 1).
- **Produces:**
  ```swift
  enum VizMode: Equatable {
      case speaking, listening, working, standby, approval, error
      init(_ state: CommsState)   // transcribing/working → .working; awaitingApproval/needsApproval → .approval
      var animates: Bool          // speaking, listening, working
      var label: String           // "SPEAKING", "LISTENING", "WORKING", "STANDBY", "APPROVAL", "FAULT"
      var roles: (main: String, hot: String, third: String)  // theme roles from the spec's palette table;
                                  // approval → standby roles; error → ("alert", "railTop", "pillAllDay")
      var labelRole: String       // standby → "dim", approval → "warn", error → "alert", working → "info", else main
  }
  struct VizEnergies: Equatable { var low: Float; var mid: Float; var high: Float }
  struct VizInput { var mode: VizMode; var bands: [Float]; var level: Float }   // bands: the speaking spectrum; level: mic 0–1
  struct VizFrame: Equatable {
      var mode: VizMode; var t: Double
      var bands: [Float]          // 28, smoothed
      var loudness: Float         // mean of bands
      var history: [Float]        // 80 loudness values, newest first; starts as 80 zeros
      var energies: VizEnergies
      static func still(_ mode: VizMode) -> VizFrame   // the frame drawn for standby, approval and error
  }
  enum VizSignal {
      static let bands = 28, historyLength = 80
      static func mirroredBand(bar: Int, of count: Int) -> Int          // k = floor(bar/count*56); k < 28 ? k : 55 - k
      static func smooth(_ new: [Float], previous: [Float], decay: Float) -> [Float]   // max(new, prev*decay)
      static func listeningBands(level: Float) -> [Float]              // level * (1 - |i-13.5|/13.5*0.6)
      static func energies(_ bands: [Float]) -> VizEnergies            // means of 0...6, 7...17, 18...27
      static func taper(_ u: Double) -> Double                         // sin²(πu)
      static func historyIndex(distance d: Double) -> Int              // min(79, floor(d*5))
      static func meshNoise(count: Int) -> [Double]                    // seed 7, x = x*16807 % 2147483647, 0.5 + x/2147483647*0.8
      static func meshHeights(_ frame: VizFrame, noise: [Double]) -> [Double]   // 41×24 row-major, the spec's C formula
      static func project(x: Double, y: Double, z: Double) -> CGPoint  // (300 + x*430/z, 95 + (1.5 - y)*430/z), mockup units
      static func size(of kind: DaxVisualizerKind, height: CGFloat) -> CGSize   // aspect 1, 1, 1.5, 1.8
      static func panelHeight(_ kind: DaxVisualizerKind) -> CGFloat    // 260, 260, 204, 170
      static let miniHeight: CGFloat = 58, miniBelow: CGFloat = 120, labelFrom: CGFloat = 150
  }
  final class VizEngine {
      init()
      /// One 1/30 s step: smooth (decay 0.84), push loudness into history, compute energies.
      /// Working input = no bands, plus the mesh pulse (loudness 0.55 for the first 0.12 s of every 1.4 s).
      func step(_ input: VizInput) -> VizFrame
  }
  ```

- [ ] **Step 1: Write the failing tests** in `tests/VizSignalTests.swift`

```swift
func testMirroredBands() {
    check(VizSignal.mirroredBand(bar: 0, of: 112) == 0 && VizSignal.mirroredBand(bar: 56, of: 112) == 27, "bass at the top, highs at the bottom")
    check((0..<56).allSatisfy { VizSignal.mirroredBand(bar: $0, of: 112) == VizSignal.mirroredBand(bar: 111 - $0, of: 112) }, "halves mirror")
    check(VizSignal.mirroredBand(bar: 27, of: 112) == 13 && VizSignal.mirroredBand(bar: 20, of: 40) == 27, "spread over 28 bands, mini count")
}

func testSmoothingFallsSlowly() {
    check(VizSignal.smooth([0.2, 0.9], previous: [1, 0.1], decay: 0.84) == [0.84, 0.9], "rise fast, fall at 0.84")
}

func testEnergiesSplit() {
    var b = [Float](repeating: 0, count: 28)
    for i in 0...6 { b[i] = 0.7 }
    for i in 18...27 { b[i] = 0.2 }
    let e = VizSignal.energies(b)
    check(abs(e.low - 0.7) < 1e-5 && e.mid == 0 && abs(e.high - 0.2) < 1e-5, "energies \(e)")
}

func testTaperZeroAtEnds() {
    check(abs(VizSignal.taper(0)) < 1e-9 && abs(VizSignal.taper(1)) < 1e-9 && abs(VizSignal.taper(0.5) - 1) < 1e-9, "taper")
}

func testHistoryCapsAndIndexes() {
    let engine = VizEngine()
    var f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 1, count: 28), level: 0))
    for _ in 0..<99 { f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 0, count: 28), level: 0)) }
    check(f.history.count == 80, "history \(f.history.count)")
    check(VizSignal.historyIndex(distance: 0.39) == 1 && VizSignal.historyIndex(distance: 100) == 79, "index")
}

func testMeshRipplesFromCentre() {
    let engine = VizEngine()
    let f = engine.step(VizInput(mode: .speaking, bands: [Float](repeating: 0.9, count: 28), level: 0))
    let h = VizSignal.meshHeights(f, noise: [Double](repeating: 1, count: 41 * 24))
    let centre = 10 * 41 + 20, corner = 23 * 41 + 0   // z row 10 = 5.3 (d = 0.1), x column 20 = 0
    check(h.count == 41 * 24 && h[centre] > h[corner] + 0.1, "centre \(h[centre]) corner \(h[corner])")
}

func testStillModesDontAnimate() {
    check(!VizMode.standby.animates && !VizMode.approval.animates && !VizMode.error.animates, "still modes animate")
    check(VizMode(.awaitingApproval(ask("r1"))) == .approval && VizMode(.transcribing) == .working, "mapping")
    check(VizMode.approval.label == "APPROVAL" && VizMode.error.label == "FAULT", "labels")
}

func testVisualizerSizes() {
    check(VizSignal.size(of: .ring, height: VizSignal.panelHeight(.ring)) == CGSize(width: 260, height: 260), "ring")
    check(VizSignal.size(of: .mesh, height: VizSignal.panelHeight(.mesh)) == CGSize(width: 306, height: 204), "mesh")
    check(VizSignal.size(of: .scope, height: VizSignal.panelHeight(.scope)) == CGSize(width: 306, height: 170), "scope")
}

func testListeningShapeIsFlatter() {
    let b = VizSignal.listeningBands(level: 1)
    check(b.count == 28 && b[13] > b[0] && abs(b[0] - 0.4) < 1e-5, "listening shape \(b[0]) \(b[13])")
}
```

`ask("r1")` is the existing helper in `tests/CommsModelTests.swift`, which is in the same test executable.

- [ ] **Step 2: Run the tests to make sure they fail**

Run: `tests/run.sh`
Expected: it fails to compile, because `VizSignal`, `VizEngine` and `VizMode` aren't defined yet.

- [ ] **Step 3: Implement `VizSignal.swift` to the interfaces above**

`meshHeights` follows the spec's C formula exactly:
- grid x = −6 + 0.3·ix, z = 1.6 + 0.37·iz, d = hypot(x, z − 5.2);
- the history term × e^(−0.3d) × (0.55 + 0.45·cos(4d − 7t));
- within 1.2, add loudness·(1 − d/1.2)·0.9;
- multiply by the noise;
- add 0.04·sin(1.3x + t)·cos(0.9z).

- [ ] **Step 4: Run the tests to make sure they pass**

Run: `tests/run.sh`
Expected: `all N tests passed`.

- [ ] **Step 5: Commit**

```bash
git add Sources/VizSignal.swift tests/VizSignalTests.swift tests/run.sh tests/main.swift
git commit -m "feat: signal math for Dax's voice visualizers"
```

---

### Task 5: The visualizer view, its driver, and the sensor ring

**Files:**
- Create: `Sources/DaxVisualizer.swift`: `DaxVisualizer` (the view that picks a kind) and `VizDriver`.
- Create: `Sources/VizRing.swift`.
- Modify: `tools/comms/main.swift`: a visualizer sheet render.
- Modify: `tools/comms/README.md`.

**Interfaces:**
- **Consumes:** `VizFrame`, `VizEngine`, `VizSignal`, `VizMode` (Task 4), `DaxVisualizerKind` (Task 1), `CommsModel.state` and `level`, and `SpectrumMonitor.frame`.
- **Produces:**
  ```swift
  @MainActor final class VizDriver: ObservableObject {
      @Published private(set) var frame: VizFrame
      init(comms: CommsModel, spectrum: SpectrumMonitor)
      /// True while a surface shows a visualizer. The 30 fps timer runs only while active && frame.mode.animates;
      /// otherwise it publishes VizFrame.still(mode) once per state change and stops.
      func setActive(_ on: Bool)
      func showStill(_ frame: VizFrame)   // offline renders
  }
  struct DaxVisualizer: View {        // sizes itself with VizSignal.size(of:height:)
      let kind: DaxVisualizerKind; let frame: VizFrame; let theme: Theme; let height: CGFloat
      var label: String? = nil        // defaults to frame.mode.label
  }
  struct VizRing: View { let frame: VizFrame; let theme: Theme; let size: CGFloat; let label: String }
  ```
- **How the visualizers draw:**
  - Each one draws in a `Canvas` in mockup units: ring view box `62 -3 476 476`, centre (300, 235). Scale with `ctx.scaleBy`.
  - Stroke widths are divided by that scale, so they stay a constant number of points.
  - Colours come from `theme(frame.mode.roles.main)` and the other roles.
  - Below `VizSignal.miniBelow`, the ring uses 40 bars and strokes × 0.6.
  - At `VizSignal.labelFrom` and above, the label is drawn in the centre in `lfont(16, 600)`, colour `theme(frame.mode.labelRole)`.
  - Ring geometry: the spec's "A · Sensor ring" section, exactly.
- **`DaxVisualizer`** draws `VizRing` for `.ring`. Until Task 6, it draws `VizRing` for the other kinds too.

- [ ] **Step 1: Add the render first**

In `tools/comms/main.swift`, render a sheet `viz-ring.png`: the ring at 260 pt and at 58 pt, in each of the six modes, on the stand-in wallpaper. Speaking uses `demoSpectrum()` through `VizEngine`, stepped about 20 times. Listening uses `listeningBands(level: 0.7)`. Working is stepped to t ≈ 1. Pass the frames with `VizDriver.showStill`, or pass a `VizFrame` straight to the view. Never start a timer in a render.

- [ ] **Step 2: Build the render tool to make sure it fails**

Run: the `swiftc` line in `tools/comms/README.md`.
Expected: it fails to compile, because `DaxVisualizer` and `VizRing` aren't defined yet.

- [ ] **Step 3: Implement `VizDriver`, `DaxVisualizer` and `VizRing`**

- `VizDriver` observes `comms.$state`, using the handed-over value. Its timer is a `Timer` at `1 / SpectrumAnalyzer.framesPerSecond`.
- Each tick builds a `VizInput`:
  - speaking: `spectrum.frame.levels`;
  - listening: `VizSignal.listeningBands(level: comms.level)`;
  - working: empty bands.

  It then publishes `engine.step(input)`.
- The working sweep is the spec's: bars within ±0.6 rad of an angle turning at 1.6 rad/s light at 0.45 × (1 − distance/0.6).

- [ ] **Step 4: Build and render, then look at the sheet**

Run: the README `swiftc` line, then `mkdir -p build/comms-renders && build/comms Resources/Fonts build/comms-renders`.
Expected: `build/comms-renders/viz-ring.png` exists and matches the canvas board "A · Sensor ring":
- mirrored bars;
- a loudness arc while speaking;
- a sweep while working;
- short, dim, still bars in standby;
- `APPROVAL` in warn and `FAULT` in alert;
- the mini version has 40 bars and no label.

Open it with the Read tool and check.

- [ ] **Step 5: Commit**

```bash
git add Sources/DaxVisualizer.swift Sources/VizRing.swift tools/comms/main.swift tools/comms/README.md
git commit -m "feat: the sensor ring visualizer and its driver"
```

---

### Task 6: Bloom, ripple field and signal trace

**Files:**
- Create: `Sources/VizBloom.swift`, `Sources/VizMesh.swift`, `Sources/VizScope.swift`.
- Modify: `Sources/DaxVisualizer.swift`: route each kind to its own view.
- Modify: `tools/comms/main.swift`: render sheets `viz-bloom.png`, `viz-mesh.png` and `viz-scope.png`.

**Interfaces:**
- **Consumes:** Task 4's math, and Task 5's `DaxVisualizer` and drawing conventions.
- **Produces:** `VizBloom`, `VizMesh` and `VizScope`, each with the same initializer as `VizRing` (`frame`, `theme`, `size`, `label`). For mesh and scope, `size` is the height; the width comes from `VizSignal.size`.
- **View boxes, in mockup units:**

  | Visualizer | View box |
  |---|---|
  | bloom | `40 -25 520 520` |
  | mesh | `0 70 600 400` |
  | scope | `30 85 540 300` |

- **Geometry:** the spec's B, C and D sections, exactly.
- **Glow:** `ctx.addFilter(.shadow(color:radius:))` gives bloom's glow (radius 4, 2 when mini) and scope's (3, 1.5 when mini).
- **Mesh:** precompute `VizSignal.meshNoise(count: 41*24)` once per view type, as a `static let`.
- **Labels:** mesh and scope draw no centre label.

- [ ] **Step 1: Add the three sheets to the render tool**, the same layout as `viz-ring.png`.

- [ ] **Step 2: Build to make sure it fails**

Run: the README `swiftc` line.
Expected: it fails to compile, because `VizBloom`, `VizMesh` and `VizScope` aren't defined yet.

- [ ] **Step 3: Implement the three views and the routing**

- [ ] **Step 4: Build and render, then compare each sheet with its canvas board** (B, C, D)

- **Bloom:** three traces, flares on peaks while speaking.
- **Mesh:** perspective grid, hot lines near the centre, flat in standby.
- **Scope:** three tapered waves that reach zero at both ends, a flat line in standby.

Expected: all four sheets exist and match the boards.

- [ ] **Step 5: Commit**

```bash
git add Sources/VizBloom.swift Sources/VizMesh.swift Sources/VizScope.swift Sources/DaxVisualizer.swift tools/comms/main.swift
git commit -m "feat: bloom, ripple field and signal trace visualizers"
```

---

### Task 7: The side panel window and its reveal

**Files:**
- Create: `Sources/CommsSidePanelGeometry.swift`. It imports Foundation only.
- Create: `Sources/CommsSidePanel.swift`: the window controller and its state.
- Modify: `Sources/Flyout.swift`: pull the level rule into `static func overlayLevel(focused: Bool) -> NSWindow.Level`, used by `FlyoutWindow.updateLevel()` and the side panel.
- Create: `tests/CommsSidePanelGeometryTests.swift`.
- Modify: `tests/run.sh`: add the geometry file.
- Modify: `tests/main.swift`: add the geometry tests.

**Interfaces:**
- **Produces:**
  ```swift
  enum CommsSidePanelMetrics {
      static let width: CGFloat = 390, right: CGFloat = 14, top: CGFloat = 6, bottom: CGFloat = 14, rail: CGFloat = 64
      static let sections = 5
      static let openDuration = 0.28, openStagger = 0.09, closeDuration = 0.2, closeStagger = 0.05
      static func openDelay(_ section: Int) -> Double    // section * 0.09
      static func closeDelay(_ section: Int) -> Double   // (4 - section) * 0.05
      static var closeTotal: Double                      // 0.2 + 4 * 0.05 = 0.4
      /// The panel's window frame (AppKit coordinates, bottom-left origin) in a screen's visibleFrame, with every
      /// metric × scale, clamped so it never leaves `visible` (width at most visible.width − 2 × right × scale).
      static func frame(in visible: CGRect, scale: CGFloat) -> CGRect
  }
  @MainActor final class CommsSidePanelState: ObservableObject {
      @Published var revealed = false     // drives every section's reveal mask
      @Published var focused = false
      @Published var scale: CGFloat = 1
  }
  @MainActor final class CommsSidePanelWindow: NSObject, NSWindowDelegate {
      init<Content: View>(state: CommsSidePanelState, content: Content)
      var onCancel: (() -> Void)?          // Esc while focused
      func show(on screen: NSScreen, scale: CGFloat)   // frame, orderFrontRegardless (never makeKey), revealed = true
      func hide()                          // revealed = false; ordered out after closeTotal unless shown again
  }
  ```
- **The panel uses `FlyoutPanel`** (borderless, `canBecomeKey`, Esc goes to `onCancel`), configured as `FlyoutWindow` configures it: clear, no shadow, `hidesOnDeactivate = false`, and the collection behaviour. It doesn't join `FlyoutWindow.current`.

- [ ] **Step 1: Write the failing geometry tests**

```swift
func testSidePanelFrame() {
    let vis = CGRect(x: 0, y: 80, width: 1728, height: 1000)
    check(CommsSidePanelMetrics.frame(in: vis, scale: 1) == CGRect(x: 1728 - 14 - 390, y: 80 + 14, width: 390, height: 1000 - 6 - 14), "scale 1")
    let big = CommsSidePanelMetrics.frame(in: CGRect(x: 0, y: 0, width: 600, height: 500), scale: 2)
    check(big.minX >= 0 && big.maxX <= 600 && big.minY >= 0 && big.maxY <= 500, "left the screen: \(big)")
}

func testRevealDelays() {
    check(CommsSidePanelMetrics.openDelay(0) == 0 && abs(CommsSidePanelMetrics.openDelay(4) - 0.36) < 1e-9, "open stagger")
    check(abs(CommsSidePanelMetrics.closeDelay(0) - 0.2) < 1e-9 && CommsSidePanelMetrics.closeDelay(4) == 0, "close order")
    check(abs(CommsSidePanelMetrics.closeTotal - 0.4) < 1e-9, "close total")
}
```

- [ ] **Step 2: Run the tests to make sure they fail**

Run: `tests/run.sh`
Expected: it fails to compile, because `CommsSidePanelMetrics` isn't defined yet.

- [ ] **Step 3: Implement the metrics, `overlayLevel(focused:)` and `CommsSidePanelWindow`**

`hide()` schedules `orderOut` in a `DispatchWorkItem` after `closeTotal`, and `show` cancels it. The window delegate sets the level and `state.focused` from `NSApp.isActive && panel.isKeyWindow`, as `FlyoutWindow` does.

- [ ] **Step 4: Run the tests to make sure they pass**

Run: `tests/run.sh`
Expected: `all N tests passed`. TASKS and COMMS flyouts behave as before, since `updateLevel` only changed shape.

- [ ] **Step 5: Commit**

```bash
git add Sources/CommsSidePanelGeometry.swift Sources/CommsSidePanel.swift Sources/Flyout.swift tests/CommsSidePanelGeometryTests.swift tests/run.sh tests/main.swift
git commit -m "feat: the COMMS side panel window and its geometry"
```

---

### Task 8: The side panel's sections

**Files:**
- Create: `Sources/RightRailSection.swift`: `RSection`, a mirrored `LSection`.
- Create: `Sources/CommsSidePanelViews.swift`: `CommsSidePanelRoot`, the header and VOICE.
- Create: `Sources/CommsMissionsView.swift`: MISSIONS and SYS.
- Modify: `Sources/CommsFlyoutViews.swift`: `CommsStrip` gains `meters`.
- Modify: `tools/comms/main.swift`: side panel renders.

**Interfaces:**
- **Consumes:** `CommsModel` (Tasks 2 and 3: `exchanges[].status`, `exchangeCount`, `channelOpened`, `muted`, `endTurn()`, `switchDisplay(to:)`, `hide()`), `VizDriver` and `DaxVisualizer` (Task 5), and `CommsSidePanelState` and `CommsSidePanelMetrics` (Task 7).
- **Produces:**
  ```swift
  struct RSectionCap { let label: String; let action: () -> Void }
  struct RSection<Content: View>: View {
      // As LSection, mirrored: rail on the trailing side carrying `code`, elbows top-right/bottom-right,
      // InnerCorner mirrored (skipped for outline themes), title bar running leftward from the rail.
      let theme: Theme; let railWidth: CGFloat; let railHex: String; let code: String
      var top = false; var bottom = false; var barText = ""; var barCaps: [RSectionCap] = []   // caps at the bar's left end
      @ViewBuilder let content: Content
  }
  enum StripMeters { case bars, visualizer(DaxVisualizerKind, VizDriver), none }
  // CommsStrip gains `var meters: StripMeters = .bars`:
  //   .bars        today's strip, unchanged
  //   .visualizer  listening and speaking draw DaxVisualizer at VizSignal.miniHeight beside the label; other states as today
  //   .none        no Meter, SpectrumBars or WorkingSweep; speaking shows the first line of her reply;
  //                and "ESC DENIES AND ENDS" is left out
  struct CommsSidePanelRoot: View {
      @ObservedObject var model: Model; @ObservedObject var comms: CommsModel
      @ObservedObject var state: CommsSidePanelState; @ObservedObject var viz: VizDriver
  }
  ```
- **Layout:** the spec's "Side panel layout", top to bottom.

  | Section | Rail colour |
  |---|---|
  | header | `railTop` |
  | VOICE | `commsHex(comms.state, t)` |
  | MISSIONS | `railCore` |
  | LOG | `railAtmos` |
  | SYS | `railAgenda`, with `bottom: true` |

- **Header:**
  - the bar text `"COMMS · \(name)"`, with caps `HIDE ✕` (`comms.hide()`) and `◂ POP OUT` (`comms.switchDisplay(to: .flyout)`);
  - her name in `lfont(46, 600)`, in `accent`;
  - a state pill with `comms.state.label` on `commsHex(comms.state, t)`;
  - the hotkey hint in `dim`;
  - the line `"SINCE \(hh:mm of channelOpened) · \(exchangeCount) EXCHANGES"`, or `"NO EXCHANGES YET"` when `channelOpened` is nil.
- **Reveal:** each section gets a trailing-anchored mask, from width 0 to full, driven by `state.revealed`:
  - when revealing: `.animation(.easeOut(duration: openDuration).delay(openDelay(i)), value:)`;
  - when hiding: `.easeIn(duration: closeDuration).delay(closeDelay(i))`.
- **VOICE:**
  - `DaxVisualizer` at `VizSignal.panelHeight(config.visualizer)`;
  - `CommsStrip(meters: .none)`;
  - `TodoPill`s: `TALK` (`toggle()`), `MUTE` (on while `muted`), `NEW CONVO` (`newConversation()`), and `END` while `state.isBusy` (`endTurn()`).
- **MISSIONS:**
  - Header text: `"\(active) ACTIVE · \(finished) DONE"`.
  - Rows: `exchanges`, newest at the bottom, as many as fit. Each row is the status code pill in its colour (the spec's table) and `missionTitle(you)`, on one line and truncated.
  - A `.waiting` row adds `APPROVE` and `DENY` pills (`approve()`, `deny()`).
  - An `.active` row shows `WorkingSweep` under it.
- **LOG:** `CommsLog`, at least 120 pt tall, newest at the bottom.
- **SYS:** `MLX-AUDIO ONLINE`, or `MLX-AUDIO OFFLINE · voicemode service start mlx-audio` when `standbyNote == CommsModel.offlineNote`.

- [ ] **Step 1: Add the side panel renders first**

Render `comms-panel-<state>.png` for standby, listening, working, speaking, approval (with a WAIT row), error and a long history. First, extend `CommsModel.stage(...)` so it also sets `exchangeCount` (default `exchanges.count`) and `channelOpened` (default nil). Then use `comms.stage(...)` with exchanges carrying statuses, set `state.revealed = true`, and `viz.showStill(...)` with the matching frame, using `config.visualizer = .ring`. Also render one speaking panel for each of the other three kinds. The image is 1728×1117 with the panel against its right edge.

- [ ] **Step 2: Build to make sure it fails**

Run: the README `swiftc` line.
Expected: it fails to compile, because `RSection` and `CommsSidePanelRoot` aren't defined yet.

- [ ] **Step 3: Implement `RSection`, the five sections and `StripMeters`**

`CommsPanel` passes `.bars` until Task 9.

- [ ] **Step 4: Build, render and check against the canvas "Side panel" board**

Check these:
- the rail on the right, with its labels;
- the elbows at top right and bottom right;
- HIDE and POP OUT at the left end of the title bar;
- the visualizer centred;
- the WAIT row has APPROVE and DENY;
- LOG shows the newest line at the bottom;
- nothing is clipped at a 1117 pt height.

Also run the existing flyout renders and confirm they're unchanged.

- [ ] **Step 5: Commit**

```bash
git add Sources/RightRailSection.swift Sources/CommsSidePanelViews.swift Sources/CommsMissionsView.swift Sources/CommsFlyoutViews.swift tools/comms/main.swift
git commit -m "feat: the COMMS side panel's header, voice, missions, log and sys sections"
```

---

### Task 9: Wiring, menu bar, DOCK and the flyout visualizer

**Files:**
- Modify: `Sources/CommsController.swift`. It owns `VizDriver` and the side panel, and decides which surface follows `comms.isOpen`.
- Modify: `Sources/CommsFlyout.swift`. `show(_:)` also requires `comms.config.display == .flyout`. Add `sync()`.
- Modify: `Sources/TodoFlyoutViews.swift`. `TodoPanelFrame` gains `var dock: (() -> Void)? = nil`: a `DOCK ▸` cap before PIN.
- Modify: `Sources/CommsFlyoutViews.swift`. `CommsPanel` passes `dock` and the `meters` choice.
- Modify: `Sources/main.swift`. The two submenus and their actions.
- Modify: `README.md`. The COMMS prose: the side panel, how to show and hide it, the menu, END and MUTE.
- Modify: `tools/comms/main.swift`. A flyout render with DOCK, and one with the mini ring.

**Interfaces:**
- **Consumes:** everything above. Also `AppConfig.setDax` and `Model.tick()`.
- **Produces:**
  ```swift
  // CommsController
  let viz: VizDriver                     // one, shared by both surfaces
  private var sidePanel: CommsSidePanelWindow?
  /// Shows the surface that matches comms.isOpen and config.display, hides the other, and keeps the viz
  /// driver active only while a shown surface draws a visualizer.
  private func syncSurfaces()
  ```
- **The rules:**
  - **When `syncSurfaces()` runs:**
    - from the existing `comms.$isOpen` sink, using the handed-over value;
    - from `apply(_:)` after `comms.config = cfg`;
    - when the slot window moves.
  - **The side panel shows when** `isOpen && model.showComms && display == .panel`. It goes on the column's screen: `NSScreen.screens.first { $0.frame.intersects(slot frame) } ?? .main`.
  - **The viz driver is active when** the side panel is shown, or when the flyout is shown with `visualizerInFlyout`.
  - **`comms.onSwitchDisplay`** calls `AppConfig.setDax("display", "\"\($0.rawValue)\"")`, then `app.tick()`.
  - **Side panel Esc** calls `comms.hide()`.
  - **The flyout's `DOCK ▸`** calls `comms.switchDisplay(to: .panel)`.
  - **The flyout's meters:** `visualizerInFlyout ? .visualizer(config.visualizer, viz) : .bars`.
  - **The COMMS row** in panel mode shows no connector stub. Its status text stays visible, and its help text reads "Show/Hide \(name)'s panel".
- **Menu** (`menuNeedsUpdate`), inside the existing `if comms.enabled` block, after **New Conversation**:
  - `"\(name.capitalized) Appears In"` › `Flyout`, `Side Panel`, checkmarked from `model.cfg.dax.display`;
  - `Visualizer` › the four `DaxVisualizerKind.menuTitle`s, checkmarked, then a separator and `Show in Flyout Too`, checked from `visualizerInFlyout`.
  - **Actions:** `chooseDisplay(_:)`, `chooseVisualizer(_:)` and `toggleVisualizerInFlyout()`. Each calls `AppConfig.setDax(…)` and then `model.tick()`, as `chooseTheme` does.

- [ ] **Step 1: Add the two flyout renders first**

Add `comms-flyout-dock.png` (standby, with the DOCK cap) and `comms-flyout-mini-ring.png` (speaking, with `meters: .visualizer(.ring, viz)`).

- [ ] **Step 2: Build to make sure it fails**

Run: the README `swiftc` line.
Expected: it fails to compile, because `TodoPanelFrame(dock:)` and `CommsController.viz` aren't defined yet.

- [ ] **Step 3: Implement the wiring, the menu and the flyout changes**

- [ ] **Step 4: Build, render, and run the test suite**

Run: `tests/run.sh`, then the render build and run.
Expected: `all N tests passed`. The two new flyout renders show DOCK ▸ and a 58 pt ring beside "DAX SPEAKING".

- [ ] **Step 5: Build the app and check it by hand**

Run: `./install.sh`. It installs and relaunches the LaunchAgent; config changes are hand edits to your own config.

Check each of these:
1. **No focus steal.** In panel mode, holding ⌃⌥D while typing in another app opens the panel, and keystrokes still go to that app.
2. **Status line.** The COMMS row's status line hides and shows the panel. Hiding mid-turn lets the turn finish.
3. **HIDE ✕ and Esc** hide the panel. Afterwards, desktop icons on the right edge can be clicked.
4. **Reveal.** Sections paint in right-to-left, one after another, and close in reverse. Reopening during a close reverses smoothly.
5. **Menu → Dax Appears In.** It switches surfaces at once, mid-turn too, and an open question survives the switch. DOCK ▸ and ◂ POP OUT do the same.
6. **Menu → Visualizer.** Each choice changes the panel live. Toggling Show in Flyout Too changes the flyout strip.
7. **TASKS backlog** opened beside the panel: both stay open. Whichever was clicked last floats.
8. **CPU.** With the panel out in standby for a minute, Activity Monitor shows Ready Room near idle. The timer runs only while listening, working or speaking.
9. **END, MUTE and NEW CONVO** behave as in the spec.

- [ ] **Step 6: Commit and open the PR**

```bash
git add Sources/CommsController.swift Sources/CommsFlyout.swift Sources/TodoFlyoutViews.swift Sources/CommsFlyoutViews.swift Sources/main.swift README.md tools/comms/main.swift
git commit -m "feat: show Dax in a side panel or the flyout, chosen from the menu bar"
```

Push with `-u`. Open the PR against `claude/comms-push-to-talk-b9dd7d` until #5 merges, then retarget it to `main`. The PR body says "Part of #4", summarizes the change, and carries the manual checklist above as its test plan.
