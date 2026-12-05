# Away Team Debrief Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A finished away mission's DEBRIEF pill opens an LCARS display beside the side panel with its flags as tick boxes, and Josh talks out loud to that team's leader, who answers from the mission's own Claude session in its own voice.

**Architecture:** Missions gain a leader (name and bundled voice), ticks and a short debrief log, all in `missions.json`. A talk turn is a mission run that resumes the mission's session with talk rules appended; `MissionControl` owns its card effects (snapshot, restore, or finish), and a new `DebriefModel` owns the voice side (record, transcribe, stream, speak, cut in), sharing COMMS's recorder and player with one voice at a time. The display is a second `CommsSidePanelWindow` flush against the side panel's left edge.

**Tech Stack:** Swift 5 mode, SwiftUI + AppKit, macOS 14, one `swiftc` call; `claude -p` stream-json; mlx-audio (Parakeet STT, Qwen3-TTS Base clone, VoiceDesign for auditions).

**Spec:** `docs/superpowers/specs/2026-12-05-away-team-debrief-design.md`

## Global Constraints

- macOS 14, `-swift-version 5`, one `swiftc` call (`install.sh`). No `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState` or `#Preview` (CI greps `@(State|Observable|Bindable|Entry|FocusState)\b|#Preview`).
- New Foundation-only sources go in `tests/run.sh`'s list; each test file's list joins `allTests` in `tests/main.swift`.
- Ready Room never writes Dax's `.claude/settings.json` and passes no permission mode.
- Talk turns run on `dax.missionModel`, resuming the mission's own session (`--resume <sessionID>`), with the mission rules and then the talk rules appended. They skip the five-run queue.
- Leader speech uses `dax.ttsModel` (the Base model Dax uses), cloning the leader's clip. Nothing new is loaded.
- DEBRIEF is the theme's `alert` while any flag is unticked; otherwise the usual pill color.
- The display: about 1.5 × the side panel's width (585 pt at scale 1), top-aligned with it, never takes the keyboard, never covers the side panel. One display at a time.
- The debrief log keeps the last 20 lines.
- The card's activity while a leader answers: `TALKING WITH JOSH`. Display states: STANDBY, LISTENING, TRANSCRIBING, WORKING, SPEAKING, FAULT.
- Commits: conventional types, each message ending `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Never push to a shared branch or merge without Josh's OK.
- Shell is zsh: use `command grep`, `command ls`, `set -o pipefail`. For backslashes in Swift test literals use raw strings `#"..."#`.
- Commands, from the worktree root `/Users/josh/repos/ready-room/.claude/worktrees/away-team-debrief`:
  - Tests: `bash tests/run.sh 2>&1 | tail -3` → `all N tests passed`
  - App compile: `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift -o build/ReadyRoom` → no errors
  - Grep: `command grep -rnE '@(State|Observable|Bindable|Entry|FocusState)\b|#Preview' Sources tools` → no output

## Review Focus

1. **Ready Room quits mid-talk.** A plain question in flight: the card comes back as it was (DONE stays DONE, not INT). A change in flight (after its first tool call): INT, like any run. Test: `testQuitMidTalkKeepsCard` (Task 5).
2. **Dax acts on a card while Josh talks to its leader.** `message_mission` is held and sent after the talk ends; `cancel_mission` during a plain answer restores the card instead of ENDED. Tests: `testDaxMessageDuringTalkIsHeld`, `testDaxCancelDuringAnswerRestores` (Task 5).
3. **A reply with a broken or unclosed result block.** Nothing from the fence on is shown or spoken, and a block whose JSON won't read leaves the card as it was. Tests: `testFenceGateHidesUnclosedBlock`, `testBlockInReply` (Task 4), `testBadBlockRestoresCard` (Task 5).
4. **An older `missions.json`, or ticks left over from a previous result.** Cards saved before this change load with a leader and empty ticks and log; a stale tick index never counts or crashes. Tests: `testOldMissionFileLoads`, `testFlagsLeftIgnoresStaleTicks` (Task 2), `testLoadGivesOldMissionsLeaders` (Task 3).
5. **A leader whose voice isn't bundled any more** (a voice dropped in a later install, or none at all). It speaks in Dax's voice rather than failing. Test: `testProfileFallsBackForUnknownVoice` (Task 3).

---

### Task 1: Leader voice auditions (for Josh to pick)

No app code. Produces candidates and previews so Josh can pick while the code is built. Task 9 bundles his picks.

**Files (in `~/repos/dax`, Dax's folder):**
- Create: `styles/leaders.txt`
- Output: `takes/leaders/*.wav`, `takes/leaders/previews/*-clone.wav`

**Interfaces:**
- Produces: candidate clips named `<style>-<n>.wav`; each says `reference-line.txt`, so its transcript is that line.

- [ ] **Step 1: Write `styles/leaders.txt`**: 10 `name|instruct` lines, 5 women and 5 men, ages late 20s to 50s, varied American, British, Irish, Australian and Indian English. Plain and natural: an officer reporting to a colleague, calm, conversational, no acting, no announcer voice, no whisper. Names are one lowercase word (`ana`, `marcus`, …).
- [ ] **Step 2: Render takes.** Run: `cd ~/repos/dax && ./audition.sh styles/leaders.txt 2`. Expected: 20 files in `takes/leaders/`, each 4–9 s in `index.tsv`.
- [ ] **Step 3: Drop glitched takes.** Run: `./check-takes.sh takes/leaders`. Expected: a MATCH/DIFF line per take. Move DIFF takes to `takes/leaders/rejects/`.
- [ ] **Step 4: Render cloned previews.** Run: `SAY="Done. The label's fixed and the issue link is rebuilt. One thing to check: the Gong snippet is still a placeholder." ./preview-clones.sh takes/leaders`. Expected: one `-clone.wav` per kept take.
- [ ] **Step 5: Hand them to Josh.** Send the previews in one SendUserFile call and ask which 6–8 sound natural. Don't wait: carry on with Task 2. Nothing to commit (Dax's folder isn't a repo).

---

### Task 2: Mission data: leader, ticks, debrief log

**Files:**
- Modify: `Sources/AwayMission.swift` (new types and fields, `init(from:)`, `flagsLeft`; remove `checkLabel`)
- Modify: `Sources/MissionControl.swift` (`toggleCheck`)
- Test: `tests/AwayMissionTests.swift`, `tests/MissionControlTests.swift`

**Interfaces:**
- Produces:
  - `struct TeamLeader: Codable, Equatable { let name: String; let voice: String? }` and `var firstName: String` (the first word of `name`). `voice` is a bundled voice id; nil means Dax's voice.
  - `enum DebriefSpeaker: String, Codable { case josh, leader }`, `struct DebriefLine: Codable, Equatable { let speaker: DebriefSpeaker; let text: String }`
  - On `AwayMission`: `var leader: TeamLeader? = nil`, `var checked: [Int] = []` (ticked flag indices), `var debrief: [DebriefLine] = []`, `static let debriefLimit = 20`, `static func trimmed(_ lines: [DebriefLine]) -> [DebriefLine]` (the last 20), `var flagsLeft: Int`, `static let debriefLabel = "DEBRIEF"`
  - `MissionControl.toggleCheck(id: String, index: Int)`

- [ ] **Step 1: Write the failing tests** (add each to `awayMissionTests` / `missionControlTests`; delete the `checkLabel` assertion at `AwayMissionTests.swift:114`)

```swift
func testOldMissionFileLoads() throws {
    // A card as away missions saved it: no leader, checked or debrief keys.
    let json = #"{"id":"M1","title":"T","description":"D","brief":"B","folder":"/r/x","status":"done","started":"2026-12-05T09:00:00Z","seen":true,"reported":true,"held":[]}"#
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    let m = try d.decode(AwayMission.self, from: Data(json.utf8))
    check(m.leader == nil && m.checked == [] && m.debrief == [] && m.status == .done && m.seen, "old card \(m)")
}

func testNewFieldsRoundTrip() throws {
    var m = sampleMission("M1", .done)
    m.leader = TeamLeader(name: "Priya Okafor", voice: "ana")
    m.checked = [0]
    m.debrief = [DebriefLine(speaker: .josh, text: "Is the label right?"), DebriefLine(speaker: .leader, text: "Yes.")]
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    check(try d.decode(AwayMission.self, from: e.encode(m)) == m, "round trip")
    check(m.leader?.firstName == "Priya", "first name")
}

func testFlagsLeftIgnoresStaleTicks() {
    var m = sampleMission("M1", .done)
    m.result = MissionResult(summary: "s", links: [], assumptions: ["a", "b", "c"])
    m.checked = [0, 2]
    check(m.flagsLeft == 1, "two of three ticked: \(m.flagsLeft)")
    m.checked = [0, 7]
    check(m.flagsLeft == 2, "index 7 is stale: \(m.flagsLeft)")
    m.result = nil
    check(m.flagsLeft == 0, "no result")
}

func testDebriefKeepsLastTwenty() {
    let lines = (1...25).map { DebriefLine(speaker: .josh, text: "\($0)") }
    let kept = AwayMission.trimmed(lines)
    check(kept.count == 20 && kept.first?.text == "6" && kept.last?.text == "25", "kept \(kept.map(\.text))")
}

func testToggleCheckSaves() {
    onMain {
        let rig = MissionRig(preload: MissionFile(nextNumber: 2, missions: [sampleMission("M1", .done)]))
        rig.control.toggleCheck(id: "M1", index: 0)
        check(rig.mission("M1")?.checked == [0] && rig.store.load().missions.first?.checked == [0], "ticked and saved")
        rig.control.toggleCheck(id: "M1", index: 5)  // sampleMission has one assumption
        check(rig.mission("M1")?.checked == [0], "out of range ignored")
        rig.control.toggleCheck(id: "M1", index: 0)
        check(rig.mission("M1")?.checked == [], "unticked")
    }
}
```

- [ ] **Step 2: Run them to see them fail.** Run: `bash tests/run.sh 2>&1 | tail -3`. Expected: compile errors naming `TeamLeader`, `checked`, `toggleCheck`.
- [ ] **Step 3: Implement** the Interfaces above. `init(from:)` goes in an `extension AwayMission`, decoding the new keys with `decodeIfPresent` and defaults (Encodable and the memberwise init stay synthesized). `flagsLeft` = assumption count minus the distinct `checked` indices inside it. `toggleCheck` ignores an unknown id or an index outside the current assumptions, and saves.
- [ ] **Step 4: Run the tests.** Run: `bash tests/run.sh 2>&1 | tail -3`. Expected: `all N tests passed` (N = 304 + 5).
- [ ] **Step 5: Commit**

```bash
git add Sources/AwayMission.swift Sources/MissionControl.swift tests/AwayMissionTests.swift tests/MissionControlTests.swift
git commit -m "feat: missions keep a leader, flag ticks and a debrief log"
```

(`CommsMissionsView.swift` calls `checkLabel` until Task 7: replace `AwayMission.checkLabel(n)` there with `AwayMission.debriefLabel` now, so the app compiles.)

---

### Task 3: Leaders: bundled voices, picking, briefing

**Files:**
- Create: `Sources/LeaderVoices.swift`; add it to `tests/run.sh`
- Modify: `Sources/MissionControl.swift` (init params; assign in `start` and at load; `briefingLines`)
- Modify: `Sources/MissionTools.swift` (`listing` adds `"leader"`)
- Test: `tests/LeaderVoicesTests.swift` (new list `leaderVoicesTests` in `tests/main.swift`), `tests/MissionControlTests.swift`, `tests/MissionToolsTests.swift`

**Interfaces:**
- Consumes: `TeamLeader` (Task 2), `VoiceProfile.load(directory:)`.
- Produces:
  - `struct LeaderVoice: Equatable { let id: String; let profile: VoiceProfile; let names: [String] }`
  - `enum LeaderVoices { static func load(directory: URL) -> [LeaderVoice]; static func profile(for voice: String?, in voices: [LeaderVoice]) -> VoiceProfile? }`. `load` reads each subfolder as `<id>/default.wav`, `default.txt` (via `VoiceProfile.load`) and `names.txt` (one full name per line; blank and `#` lines skipped). A folder missing any of the three, or with no names, is skipped. Sorted by id.
  - `enum LeaderPicker { static let fallbackNames: [String]; static func pick(voices: [LeaderVoice], inUse: [TeamLeader], random: (Int) -> Int) -> TeamLeader }`. `random(n)` returns an index in `0..<n`. Algorithm: candidates are voices no leader in `inUse` has (all voices when none are free); take `candidates[random(count)]`; its names minus names in use (all its names when none are free); take one with `random`. With no voices: a name from `fallbackNames` the same way, voice nil. `fallbackNames`: 8 natural women's full names (they're spoken in Dax's voice).
  - `MissionControl.init(..., voices: [LeaderVoice] = [], random: @escaping (Int) -> Int = { Int.random(in: 0..<$0) })`. `start` gives the new card `LeaderPicker.pick(voices:inUse: missions.compactMap(\.leader), random:)`. At init, each loaded card without a leader gets one, in order, and the file is saved if any did.
  - `briefingLines`: `"\(id) \(title) (\(leader.name)'s team): \(state)"`. `list_missions` entries gain `"leader": name`.
  - `MissionRig.init(preload:root:voices: [LeaderVoice] = [])` passes `random: { _ in 0 }`.

- [ ] **Step 1: Write the failing tests**

```swift
/// <dir>/<id>/default.wav, default.txt and names.txt for each id; `names: nil` leaves names.txt out.
func voiceFolder(_ voices: [(id: String, names: String?)]) -> URL { /* writes a 1-sample WAV and "Hello." */ }

func testLoadVoices() {
    let dir = voiceFolder([("ben", "# men\nBen Archer\n\nOwen Hale\n"), ("ana", "Ana Ruiz"), ("zed", nil)])
    let voices = LeaderVoices.load(directory: dir)
    check(voices.map(\.id) == ["ana", "ben"], "ids \(voices.map(\.id))")
    check(voices[1].names == ["Ben Archer", "Owen Hale"] && voices[0].profile.refText == "Hello.", "contents")
}

func testPickAvoidsVoicesAndNamesInUse() {
    let v = LeaderVoices.load(directory: voiceFolder([("v1", "Ana Ruiz\nBea Cole"), ("v2", "Cal Ng")]))
    let picked = LeaderPicker.pick(voices: v, inUse: [TeamLeader(name: "Ana Ruiz", voice: "v1")], random: { _ in 0 })
    check(picked == TeamLeader(name: "Cal Ng", voice: "v2"), "picked \(picked)")
}

func testPickReusesVoiceWithFreshName() {
    let v = LeaderVoices.load(directory: voiceFolder([("v1", "Ana Ruiz\nBea Cole"), ("v2", "Cal Ng")]))
    let used = [TeamLeader(name: "Ana Ruiz", voice: "v1"), TeamLeader(name: "Cal Ng", voice: "v2")]
    check(LeaderPicker.pick(voices: v, inUse: used, random: { _ in 0 }) == TeamLeader(name: "Bea Cole", voice: "v1"), "fresh name")
}

func testPickWithoutVoicesUsesFallback() {
    let used = [TeamLeader(name: LeaderPicker.fallbackNames[0], voice: nil)]
    check(LeaderPicker.pick(voices: [], inUse: used, random: { _ in 0 }) == TeamLeader(name: LeaderPicker.fallbackNames[1], voice: nil), "fallback")
}

func testProfileFallsBackForUnknownVoice() {
    let v = LeaderVoices.load(directory: voiceFolder([("v1", "Ana Ruiz")]))
    check(LeaderVoices.profile(for: "v1", in: v) == v[0].profile, "known")
    check(LeaderVoices.profile(for: "gone", in: v) == nil && LeaderVoices.profile(for: nil, in: v) == nil, "unknown or none is Dax's")
}

func testStartPicksLeader() {   // MissionControlTests
    onMain {
        let rig = MissionRig(); defer { rig.agent.drain() }
        rig.launch("Acme FR"); rig.launch("Globex")
        check(rig.mission("M1")?.leader == TeamLeader(name: LeaderPicker.fallbackNames[0], voice: nil), "M1 \(String(describing: rig.mission("M1")?.leader))")
        check(rig.mission("M2")?.leader?.name == LeaderPicker.fallbackNames[1], "M2 avoids M1's name")
    }
}

func testLoadGivesOldMissionsLeaders() {
    onMain {
        let rig = MissionRig(preload: MissionFile(nextNumber: 3, missions: [sampleMission("M1", .done), sampleMission("M2", .fault)]))
        let names = rig.control.missions.compactMap(\.leader?.name)
        check(names.count == 2 && Set(names).count == 2, "leaders \(names)")
        check(rig.store.load().missions.allSatisfy { $0.leader != nil }, "saved")
    }
}
```

Update `testBriefingLines` to expect `"M1 Acme FR (\(n1)'s team): running, READING SLACK"` (n1 = M1's leader name), and the existing `list_missions` test in `MissionToolsTests` to expect `"leader"`.

- [ ] **Step 2: Run them to see them fail.** Expected: compile errors naming `LeaderVoices`, `LeaderPicker`.
- [ ] **Step 3: Implement** the Interfaces above.
- [ ] **Step 4: Run the tests.** Expected: `all N tests passed`.
- [ ] **Step 5: Commit** `feat: each away team gets a leader with a name and voice` (Sources/LeaderVoices.swift, MissionControl, MissionTools, tests, run.sh, main.swift).

---

### Task 4: Talk run plumbing: run mode, talk rules, result block, fence gate

**Files:**
- Create: `Sources/TalkText.swift` (FenceGate); add to `tests/run.sh`
- Modify: `Sources/MissionRun.swift` (`MissionRunMode`, `MissionRules.talk`, `MissionRules.forRun`, runner signature)
- Modify: `Sources/MissionControl.swift` (protocol signature; pass `.work` everywhere for now)
- Modify: `Sources/AwayMission.swift` (`MissionResult.block(in:)`)
- Modify: `tests/MissionControlTests.swift` (`FakeMissionAgent`, `Call.mode`), `tools/comms/main.swift` (`StagedMissionAgent`)
- Test: `tests/MissionRunTests.swift`, `tests/AwayMissionTests.swift`, `tests/TalkTextTests.swift` (new list `talkTextTests`)

**Interfaces:**
- Produces:
  - `enum MissionRunMode: Equatable { case work; case talk(leader: String) }`
  - `MissionAgent.run(id:prompt:resume:folder:mode: MissionRunMode, permissions:progress:)`; `FakeMissionAgent.Call` gains `let mode: MissionRunMode`.
  - `MissionRules.forRun(folder: String, mode: MissionRunMode) -> String`: `.work` is `text(folder:)`; `.talk` is `text(folder:) + "\n\n" + talk(leader:)`. `MissionRunner` passes it to `MissionArguments.make(rules:)`.
  - `MissionRules.talk(leader: String) -> String`, this exact copy:

```
You're <leader>, the leader of this away team, talking with Josh out loud about your team's work.
- Answer in one to three short spoken sentences, in the first person, from what your team did. You may ask him one short question.
- No markdown, lists, links or file paths in what you say: it's read aloud, and the card already shows your links.
- If he only asks something, answer it and don't add a mission-result block. This replaces the mission rules' closing block for these turns.
- If he asks for a change, first say in one sentence what you'll do, then make it. When it's done, say in a sentence or two what changed, then end with a new mission-result block as the mission rules describe.
- The mission rules still apply: never send, post, file or push anything.
```

  - `MissionResult.block(in reply: String) -> MissionResult?`: the last `mission-result` block whose JSON reads, else nil (reuse `split` and `decode`).
  - `struct FenceGate { mutating func append(_ piece: String) -> String; mutating func flush() -> String; static func visible(_ full: String) -> String }`: passes streamed text through until a line whose trimmed start is ```` ``` ````; that line and everything after are dropped for good. Only a line's start can be held back (while it's whitespace or a prefix of ```` ``` ````), so speech isn't delayed; `flush` returns a held start that never became a fence.

- [ ] **Step 1: Write the failing tests**

```swift
func testTalkRulesNameTheLeader() {
    let rules = MissionRules.forRun(folder: "/r/x", mode: .talk(leader: "Priya Okafor"))
    check(rules.hasPrefix(MissionRules.text(folder: "/r/x")), "mission rules first")
    check(rules.contains("You're Priya Okafor, the leader") && rules.contains("one to three short spoken sentences")
          && rules.contains("don't add a mission-result block"), "talk rules")
    check(MissionRules.forRun(folder: "/r/x", mode: .work) == MissionRules.text(folder: "/r/x"), "work runs unchanged")
}

func testBlockInReply() {
    let reply = "Drafted.\n\n```mission-result\n{\"summary\":\"FR drafted\",\"links\":[],\"assumptions\":[]}\n```"
    check(MissionResult.block(in: reply)?.summary == "FR drafted", "block read")
    check(MissionResult.block(in: "Yes, it's customer-sanchez.") == nil, "no block")
    check(MissionResult.block(in: "Fixed.\n```mission-result\n{\"summary\": \n```") == nil, "bad JSON")
}

func testFenceGatePassesProseAtOnce() {
    var g = FenceGate()
    check(g.append("Done. The lab") == "Done. The lab" && g.append("el's fixed, use `x` here.") == "el's fixed, use `x` here.", "prose and inline code")
}

func testFenceGateStopsAtFence() {
    var g = FenceGate()
    let out = g.append("Done.\n`") + g.append("``mission-result\n{\"summary\":\"x\"}\n```\nmore")
    check(out == "Done.\n" && g.flush() == "", "out \(out)")
}

func testFenceGateHidesUnclosedBlock() {
    check(FenceGate.visible("Fixed it.\n\n```mission-result\n{\"summary\":") == "Fixed it.\n\n", "unclosed")
    var g = FenceGate()
    check(g.append("Ok.\n``") == "Ok.\n" && g.flush() == "``", "held start released")
}
```

Existing `FakeMissionAgent` call comparisons and the staged agent compile with `mode`.

- [ ] **Step 2: Run them to see them fail.** Expected: compile errors naming `MissionRunMode`, `FenceGate`, `block(in:)`.
- [ ] **Step 3: Implement** the Interfaces above. `MissionControl` passes `.work` until Task 5.
- [ ] **Step 4: Run the tests, and the app compile** (MissionRunner and tools/comms change). Expected: `all N tests passed`; compile clean.
- [ ] **Step 5: Commit** `feat: talk runs: talk rules, result block lookup, fence gate`.

---

### Task 5: MissionControl talk turns

**Files:**
- Modify: `Sources/MissionControl.swift`
- Test: `tests/MissionTalkTests.swift` (new list `missionTalkTests`)

**Interfaces:**
- Consumes: `MissionRunMode`, `MissionResult.block(in:)`, `FenceGate.visible` (Task 4); `DebriefLine`, `AwayMission.trimmed` (Task 2); `TeamLeader` (Task 3).
- Produces:
  - `enum TalkOutcome: Equatable { case started, busy, unavailable }`: `busy` while the card is live; `unavailable` for no such card or no session.
  - `enum TalkPhase: Equatable { case answering, changing }`, `@Published private(set) var talking: [String: TalkPhase]`
  - `enum TalkEnd: Equatable { case answered, changed(report: String), failed(String), stopped }`
  - `static let talkingActivity = "TALKING WITH JOSH"`
  - `func talk(id: String, text: String) -> TalkOutcome`: snapshots the card (status, error, result, finished, seen, reported, checked), appends a `.josh` debrief line, and launches at once (no queue) with `prompt: text, resume: sessionID, mode: .talk(leader: leader.name)`; the card shows running with `talkingActivity`.
  - `@discardableResult func stopTalk(id: String) -> Bool`: while answering, cancels the run, restores the card, ends `.stopped` and returns true; while changing, does nothing and returns false.
  - `private(set) var watching: String?`, `func watch(_ id: String?)`: the card whose display is open.
  - `var onTalkProgress: ((String, TurnProgress) -> Void)?`, `var onTalkEnded: ((String, TalkEnd) -> Void)?`: a talk run's `.text`, `.textDone` and `.tools` go to `onTalkProgress`. The first `.tools` makes it `.changing` and the card shows the tool line as usual.
  - Ending a talk run (in `ended`, or in `stopTalk`), whatever the outcome, appends a `.leader` line of `FenceGate.visible` of its streamed reply when that's not empty, trimmed to 20, and clears `talking`:
    - Success with `block(in: turn.result?.text ?? turn.streamedText)` → `finish(result:)`, `checked = []`; if `watching == id`, `seen = true, reported = true`; ends `.changed(report:)` with the visible text after the last tool call, trimmed.
    - Success without a block, or with an unreadable one → restore the snapshot; `.answered`.
    - Stale resume → restore; `.failed("This team's conversation is gone from this Mac.")`.
    - Error result or thrown error while answering → restore; `.failed(<message as describe(_:) gives it>)`. While changing → as any run (FAULT / ENDED).
    - Held messages then go as they do now (only from DONE).
  - `cancel(id:)` on an answering talk is `stopTalk` and returns true. `save()` writes an answering talk's card as its snapshot, so a quit keeps it.

- [ ] **Step 1: Write the failing tests** (all `onMain`; `talkRig()` is `MissionRig(preload: MissionFile(nextNumber: 2, missions: [sampleMission("M1", .done)]))`; `ends` records `onTalkEnded`)

| Test | Does | Asserts |
|---|---|---|
| `testTalkResumesWithTalkRules` | `talk("M1", "Is the label right?")` | `.started`; call `(M1, "Is the label right?", resume "s-M1", mode .talk(leader: M1's name))`; card `.running`, activity `talkingActivity`, `talking == .answering`; debrief `[josh "Is the label right?"]` |
| `testAnswerWithoutBlockRestoresCard` | acknowledge; talk; finish `turn("Yes, it's customer-sanchez.")` | status `.done`, result, finished, seen true, reported unchanged; `talking`/activity nil; ends `[("M1", .answered)]`; last debrief line `leader "Yes, it's customer-sanchez."` |
| `testFaultCardKeepsErrorAfterTalk` | preload M1 `.fault` with error "Stopped after 30 min"; talk; finish plain | `.fault`, same error |
| `testChangeWithBlockFinishesCard` | toggleCheck 0; talk; stream `.text("I'll fix the label.")`, `.tools([Edit])`, `.text("\n\nDone. The label's fixed.")`; finish with that text + a block (summary "FR redrafted", assumptions ["Label guessed"]) | `talking` was `.changing` and activity the Edit line after the tool; result summary "FR redrafted"; `checked == []`; seen false, reported false; ends `.changed(report: "Done. The label's fixed.")` |
| `testWatchedChangeIsSeenAndNotReported` | `watch("M1")`; as above | seen true, reported true |
| `testStopBeforeToolRestores` | talk; `stopTalk` | true; `agent.cancelled == ["M1"]`; `.done`; ends `.stopped` |
| `testStopAfterToolKeepsRun` | talk; `.tools`; `stopTalk` | false; nothing cancelled; `.running` |
| `testTalkRefusedWhileLiveOrNoSession` | launch a fresh M2; M3 with `sessionID = nil`; "M9" | `.busy`, `.unavailable`, `.unavailable` |
| `testTalkSkipsQueue` | preload done M1; launch 5 more | `talk("M1") == .started`; 6 calls |
| `testQuitMidTalkKeepsCard` | talk | `store.load()` M1 `.done`; after `.tools`, `store.load()` M1 `.running` |
| `testDaxMessageDuringTalkIsHeld` | talk; `message("M1", "Add the Gong link")` | `.held`; after a plain finish, call 2 is `("Add the Gong link", resume "s-M1", mode .work)` |
| `testDaxCancelDuringAnswerRestores` | talk; `cancel(id: "M1")` | true; `.done`; ends `.stopped` |
| `testBadBlockRestoresCard` | talk; finish `"Fixed.\n```mission-result\n{\"summary\": \n```"` | `.done` with the old result; ends `.answered`; last debrief line `leader "Fixed."` |
| `testFailedAnswerRestoresAndReports` | talk; finish `turn("x", isError: true, errors: ["API Error"])` | `.done`; ends `.failed("API Error")` |
| `testStaleTalkFails` | talk; finish a stale-resume turn (as `testStaleResumeStartsOver` builds it) | `.done`, no second call; ends `.failed("This team's conversation is gone from this Mac.")` |

- [ ] **Step 2: Run them to see them fail.** Expected: compile errors naming `talk(id:text:)`, `TalkEnd`.
- [ ] **Step 3: Implement** the Interfaces above: `launch` takes `mode`; a private `talks: [String: Talk]` holds each talk's snapshot, phase, reply and text since its last tool call; `ended` handles talk runs before the usual path.
- [ ] **Step 4: Run the tests.** Expected: `all N tests passed`, the existing mission tests included.
- [ ] **Step 5: Commit** `feat: talk turns resume a mission's session and restore or finish its card`.

---

### Task 6: DebriefModel: talking to a leader

**Files:**
- Create: `Sources/DebriefModel.swift` (DebriefState, DebriefModel, LeaderSpeech); add to `tests/run.sh`
- Modify: `Sources/MLXAudio.swift` (`speak(_:voice:)`), `Sources/CommsModel.swift` (`onTurnStarts`, `yieldVoice`), `Sources/VizSignal.swift` (`VizMode(DebriefState)`)
- Test: `tests/DebriefModelTests.swift` (new list `debriefModelTests`), `tests/CommsModelTests.swift`, `tests/VizSignalTests.swift`

**Interfaces:**
- Consumes: Task 5's `talk`, `stopTalk`, `watch`, `talking`, `onTalkProgress`, `onTalkEnded`; `FenceGate` (Task 4); `CommsVoice`, `SentenceStream`, `SpeechText`, `HoldToTalk`, `CommsModel.problem(for:config:)`.
- Produces:
  - `enum DebriefState: Equatable { case standby, listening, transcribing, working, speaking, error(String) }` with `label` (STANDBY, LISTENING, TRANSCRIBING, WORKING, SPEAKING, FAULT) and `isLive` (listening through speaking).
  - `DebriefModel(missions: MissionControl, speech: CommsSpeech, voiceFor: @escaping (TeamLeader?) -> CommsSpeech, recorder: CommsRecorder, player: CommsPlayer, otherVoiceBusy: @escaping () -> Bool, now: @escaping () -> Date = Date.init)`; `speech` transcribes, `voiceFor` speaks.
  - `@Published private(set) var openID: String?`, `state: DebriefState`, `level: Float`, `liveReply: String`, `note: String?` (TOO SHORT, NOTHING TO DEBRIEF YET).
  - `func open(id:)`: only for a finished card or one in a talk; acknowledges it and watches it. Switching from a card whose leader is answering stops that answer (`stopTalk`); a change carries on, silently.
  - `func close()`: as switching, then `openID = nil`, `watch(nil)`.
  - `func toggle()` (TALK), `func hotkeyPressed()`, `func hotkeyReleased()` (HoldToTalk, as COMMS).
  - `var canTalk: Bool`: a card is open, has a session, and is finished, or answering (a cut-in); never while `.changing`.
  - `func yield()`: Dax is starting: stops an answer, silences the voice, cancels listening; a change carries on.
  - `var onTurnStarts: (() -> Void)?` (fired as listening begins), `var onAudioFocus: ((Bool) -> Void)?` (true listening through speaking, as COMMS).
  - Streaming: text goes through `FenceGate` into `liveReply` and `SentenceStream` → `CommsVoice`. At the first `.tools`, what's said so far is flushed and nothing more is spoken; the state is WORKING once the voice drains. On `.changed(report)` for the open card, when `state` isn't live and `otherVoiceBusy()` is false, the report is spoken in that leader's voice. `liveReply` clears when the talk ends (the log line is on the mission by then).
  - The display closes when its card leaves `missions.missions` (×).
  - `MLXAudio.speak(_ text: String, voice: VoiceProfile) async throws -> Data`; `speak(_:)` calls it with her profile. `final class LeaderSpeech: CommsSpeech { init(base: MLXAudio, profile: VoiceProfile?) }` uses `profile`, or her voice when nil.
  - `CommsModel.onTurnStarts: (() -> Void)?` (fired when her listening begins), `CommsModel.yieldVoice()` (`endTurn()` when `state.isLive`, else nothing).
  - `VizMode.init(_ state: DebriefState)`: standby → standby, listening → listening, transcribing/working → working, speaking → speaking, error → error.

- [ ] **Step 1: Write the failing tests.** `DebriefRig` holds a `MissionRig` preloaded with done M1, `speech`, `leaderSpeech` (both `FakeSpeech`), `FakeRecorder`, `FakePlayer`, `otherBusy: Box(false)`, `turnStarts: Box(0)`, a `focus: Box<[Bool]>` fed by `onAudioFocus`, a clock, and `ask(_ words:)` (sets the transcript, toggles twice).

| Test | Does | Asserts |
|---|---|---|
| `testOpenAcknowledgesAndWatches` | `open("M1")` | `openID == "M1"`, M1 seen, `missions.control.watching == "M1"` |
| `testTalkSendsWordsAndSpeaksAnswer` | open; `ask("Is the label right?")`; stream `.text("Yes. Pylon lists them as customer-sanchez.")`; finish plain | `turnStarts == 1`; call mode `.talk`; `leaderSpeech.spoken.joined(separator: " ")` contains "customer-sanchez"; `speech.spoken` empty; ends in `.standby`; focus log `[true, false]` |
| `testResultBlockIsNeverSpoken` | stream a reply with a block, finish | nothing spoken or in `liveReply` contains ```` ``` ```` or `"summary"` |
| `testVoiceStopsAtFirstTool` | stream "I'll fix the label.", `.tools`, "Editing the draft now." | spoken has the first, not "Editing"; state `.working` |
| `testReportSpokenWhenDisplayOpen` | as above, finish with "Done. The label's fixed." + block | spoken contains "Done. The label's fixed." |
| `testReportSilentWhenClosedOrBusy` | close before finish; separately `otherBusy = true` | not spoken; closed case leaves M1 unseen |
| `testCutInStopsAnswer` | `player.holdFinish`; ask; stream text; `toggle()` | M1 cancelled, `.done`; state `.listening` |
| `testTalkOffDuringChange` | ask; `.tools`; `toggle()`; `close()` | `canTalk` false; `recorder.started` unchanged; nothing cancelled |
| `testYieldStopsAnswerButNotChange` | yield while answering; new talk, `.tools`, yield | first cancelled; second not cancelled, `player.stopped > 0` |
| `testHotkeyHoldTalksToLeader` | open; press, advance clock past `HoldToTalk.minimumHold`, release | a talk call |
| `testClosingCardClosesDisplay` | open; `missions.control.close(id: "M1")` | `openID == nil` |
| `testOpenOnlyFinishedOrTalking` | `open` a freshly launched (running) M2 | `openID` stays nil |
| `testNoSessionCantTalk` | preload done M2 with `sessionID = nil`; open it | `canTalk` false; `note == "NOTHING TO DEBRIEF YET"` |
| `testTalkToAnotherCardWhileOneChanges` | preload done M1 and M2; M1 talk reaches `.tools`; open M2; ask; finish M2 plain; finish M1 with a block | M2 answered in its leader's voice; M1's report not spoken (display is on M2); M1 unseen |
| `testCommsTurnStartsAndYield` (CommsModelTests) | `onTurnStarts`; talk with `agent.hang`; `yieldVoice()`; `yieldVoice()` at standby | fired once; agent cancelled and `.standby`; the idle call changes nothing |
| `testVizModeFromDebriefState` (VizSignalTests) | each case | the mapping above |

- [ ] **Step 2: Run them to see them fail.** Expected: compile errors naming `DebriefModel`, `yieldVoice`.
- [ ] **Step 3: Implement** the Interfaces above. The DebriefModel follows CommsModel's turn shape (turn ids, `isCurrent`) with a fresh `CommsVoice` per talk; it subscribes to `onTalkProgress` / `onTalkEnded` once in `init` and handles only its own talk's id, except a `.changed` report for the open card.
- [ ] **Step 4: Run the tests.** Expected: `all N tests passed`.
- [ ] **Step 5: Commit** `feat: DebriefModel talks to a team's leader in its own voice`.

---

### Task 7: The debrief display

**Files:**
- Modify: `Sources/CommsSidePanelGeometry.swift` (`DebriefMetrics`)
- Modify: `Sources/CommsSidePanel.swift` (window init takes `width` and `frame`; drop `openAssumptions`)
- Modify: `Sources/DaxVisualizer.swift` (VizDriver init from a mode publisher)
- Create: `Sources/DebriefViews.swift` (`DebriefDisplay`)
- Modify: `Sources/CommsMissionsView.swift` (DEBRIEF pill; inline assumptions removed), `Sources/CommsSidePanelViews.swift` (passes `debrief` down)
- Modify: `Sources/CommsController.swift` (wiring)
- Test: `tests/CommsSidePanelGeometryTests.swift`

**Interfaces:**
- Consumes: `DebriefModel` (Task 6), `MissionControl.talking`, `toggleCheck` (Tasks 2, 5), `AwayMission.flagsLeft`, `debriefLabel`, `leader`, `debrief`, `LogText.attributed`.
- Produces:
  - `enum DebriefMetrics { static let width: CGFloat = 585, gap: CGFloat = 0; static func frame(panel: CGRect, visible: CGRect, scale: CGFloat) -> CGRect }`: right edge at `panel.minX - gap × scale`, same `minY` and height as the panel (the content is top-aligned in a transparent window, as the side panel's is), width `min(width × scale, room)`, where room keeps its left edge at least `CommsSidePanelMetrics.right × scale` inside `visible`.
  - `CommsSidePanelWindow.init(state:content:width: CGFloat = CommsSidePanelMetrics.width, frame: @escaping (CGRect, CGFloat) -> CGRect = CommsSidePanelMetrics.frame)`. Reusing the side panel's window keeps the display's background (and any glass main gives the side panel later) the same as the panel it grows out of.
  - `VizDriver.init(mode: AnyPublisher<VizMode, Never>, initial: VizMode, level: @escaping () -> Float, spectrum: SpectrumMonitor)`; `init(comms:spectrum:)` becomes a convenience init over it.
  - `DebriefDisplay(theme:debrief:missions:viz:kind:state:)`: RSection-built, so it grows in and out like the side panel. Header bar `AWAY TEAM <id> · <LEADER NAME>`. Left column: `DaxVisualizer` at the debrief's height, the state label, TALK (`TodoPill`, off unless `canTalk`), HIDE. Right: the title, `TO CHECK`, one row per flag (tick box, then the flag at LOG's text size; a click calls `toggleCheck`); while a change runs, the card's activity line with `WorkingSweep`; a pending question with APPROVE / DENY. LOG, full width: `mission.debrief` then `liveReply`, labelled `YOU` and the leader's first name, rendered with `LogText.attributed`.
  - The card: a finished card's row 3 ends with DEBRIEF (`alert` while `flagsLeft > 0`; `on` while its display is open), beside the link pills on DONE ("FINISHED" when it has no links) and beside RESUME on FAULT, ENDED and INT. A click acknowledges and opens, or closes when it's already open.
  - `CommsController`: one shared `VoicePlayer`; `LeaderVoices.load(directory: Bundle.main.resourceURL!.appendingPathComponent("Voices"))` passed to `MissionControl(voices:)` and `voiceFor`; `debrief.onTurnStarts = { comms.yieldVoice() }`, `comms.onTurnStarts = { debrief.yield() }`; `debrief.onAudioFocus` uses `audioFocus`; the hotkey goes to the debrief while `openID != nil` and its release to whichever got the press; a second `CommsSidePanelWindow` for the display, shown while `sidePanelShown && debrief.openID != nil`, Esc → `debrief.close()`, the side panel hiding closes it; floats while the side panel floats or `debrief.state.isLive`; its `VizDriver` is active only while it shows.

- [ ] **Step 1: Write the failing geometry tests**

```swift
func testDebriefSitsLeftOfPanel() {
    let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DebriefMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX == panel.minX && f.width == 585 && f.minY == panel.minY && f.height == panel.height, "frame \(f)")
}

func testDebriefNeverCoversPanel() {
    let visible = CGRect(x: 0, y: 0, width: 800, height: 900)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let f = DebriefMetrics.frame(panel: panel, visible: visible, scale: 1)
    check(f.maxX <= panel.minX && f.minX >= visible.minX + CommsSidePanelMetrics.right, "frame \(f)")
}

func testDebriefScales() {
    let visible = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1.25)
    check(DebriefMetrics.frame(panel: panel, visible: visible, scale: 1.25).width == 585 * 1.25, "scaled")
}
```

- [ ] **Step 2: Run them to see them fail.** Expected: compile error naming `DebriefMetrics`.
- [ ] **Step 3: Implement `DebriefMetrics`** and run the tests. Expected: `all N tests passed`.
- [ ] **Step 4: Build the rest** (window init, VizDriver init, DebriefDisplay, the card, the controller) per the Interfaces above.
- [ ] **Step 5: App compile and grep.** Expected: compile clean; grep prints nothing; `bash tests/run.sh` still passes.
- [ ] **Step 6: Commit** `feat: the debrief display beside the side panel, opened from DEBRIEF`.

---

### Task 8: Renders and docs

**Files:**
- Modify: `tools/comms/main.swift`, `tools/comms/README.md`
- Modify: `README.md` (COMMS section: DEBRIEF, leaders, talking, voices), the spec's Status line ("Approved 2026-12-05")

**Interfaces:**
- Consumes: Task 7's views; `DebriefModel` needs a render-only `stage(openID:state:liveReply:)` (like `CommsModel.stage`).

- [ ] **Step 1: Add render scenes**: the side panel with the display open on a DONE card, flags partly ticked, STANDBY, a three-line LOG; SPEAKING with `liveReply`; a change running (card ACT with a tool line, display WORKING); a FAULT card's display with DEBRIEF beside RESUME; and the cards strip showing DEBRIEF red and not red. Staged missions get leaders.
- [ ] **Step 2: Render.** Run: `mkdir -p build/comms-renders && swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom $(find Sources -name '*.swift' ! -name main.swift) tools/comms/main.swift -o build/comms && build/comms Resources/Fonts build/comms-renders`. Expected: the new PNGs. Read each: the display sits flush left of the panel, top-aligned, nothing clipped, flags readable, DEBRIEF red only with unticked flags.
- [ ] **Step 3: Fix what the renders show**, render again.
- [ ] **Step 4: Docs.** The README describes DEBRIEF, ticking, talking (TALK and the hotkey while the display is open), one voice at a time, the report after a change, and where the voices live.
- [ ] **Step 5: Commit** `docs: debrief renders and README`.

---

### Task 9: Bundle Josh's voices, then check it live

Runs once Josh has picked (Task 1).

**Files:**
- Create: `Resources/Voices/<id>/default.wav`, `default.txt`, `names.txt` per picked voice
- Modify: `install.sh` (copy `Resources/Voices`)
- Test: `tests/LeaderVoicesTests.swift`

**Interfaces:**
- Consumes: `LeaderVoices.load` (Task 3).

- [ ] **Step 1: Write the failing test**

```swift
func testBundledVoicesAreComplete() {
    let voices = LeaderVoices.load(directory: URL(fileURLWithPath: "Resources/Voices"))
    check((6...8).contains(voices.count), "voices \(voices.count)")
    check(voices.allSatisfy { $0.names.count >= 4 }, "names per voice")
    let names = voices.flatMap(\.names)
    check(Set(names).count == names.count, "a name is in two voices")
}
```

- [ ] **Step 2: Run it to see it fail.** Expected: `voices 0`.
- [ ] **Step 3: Copy each picked take** to `Resources/Voices/<style>/default.wav`; `default.txt` is `~/repos/dax/reference-line.txt`; `names.txt` holds 5–8 natural full names that fit that voice. Add `mkdir -p "$STAGED/Contents/Resources/Voices"` and `cp -R "$HERE/Resources/Voices/." "$STAGED/Contents/Resources/Voices/"` to `install.sh` beside the Fonts copy.
- [ ] **Step 4: Run the tests.** Expected: `all N tests passed`.
- [ ] **Step 5: Commit** `feat: bundle the leader voices`.
- [ ] **Step 6: Install and check live.** Run: `./install.sh </dev/null`. Then, with mlx-audio up: start a small mission through Dax ("summarize the open customer-hawking issues into findings.md"); when it's DONE, click DEBRIEF, tick a flag, ask "Why did you pick those issues?" by TALK and by the hotkey, and ask for a small change ("add the issue numbers to findings.md"). Expected: answers in 1–3 sentences in the leader's voice; the card says TALKING WITH JOSH, then ACT with tool lines for the change; the report is spoken with the display open; the ticks reset with the new result; Dax's hotkey works again once the display is closed. Note anything off for Josh.

---

## After the last task

Full test run, app compile, grep; then the whole-branch review (subagent-driven: the final reviewer; native: one fresh reviewer on the most capable model). Push `claude/away-team-debrief` and open a PR against `claude/away-missions` only with Josh's OK, with a voice test plan like #10's.
