# Away Missions (COMMS phase 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dax can send long requests off as concurrent away missions, each a background `claude -p` run with its own card in the side panel's MISSIONS section.

**Architecture:** Ready Room serves a small MCP server on 127.0.0.1. Dax's turns get its four mission tools through `--mcp-config`. `MissionControl`, an `@MainActor` model, owns the cards, the queue (5 running at most), approvals, and persistence in `~/.config/ready-room/missions.json`. `MissionRunner` starts one `ClaudeProcess` per run, reusing phase 1's live permission prompts and phase 2's `ToolStatus`. Cards replace #8's one-row-per-conversation MISSIONS rows.

**Tech Stack:** Swift 5 mode, SwiftUI and AppKit, Network.framework (`NWListener`), no dependencies. Built with one `swiftc` call (`install.sh`). Tests use the Foundation-only harness in `tests/run.sh`.

**Spec:** `docs/superpowers/specs/2026-12-05-away-missions-design.md`. Read it first; this plan argues from it.

## Global Constraints

- Target `$(uname -m)-apple-macos14.0` with `-swift-version 5`, and no package dependencies.
- CI bans SwiftUI macros: `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState`, `#Preview`. Use `ObservableObject` and `@Published`, as the rest of the app does.
- Every new Foundation-only source file goes on the `swiftc` line in `tests/run.sh`, and every new test list goes into `allTests` in `tests/main.swift`. Tests are free functions `func testX()` collected in a `let <area>Tests: [(String, () throws -> Void)]` array. `@MainActor` code runs inside `onMain { }`.
- At most 5 missions running at once (`MissionControl.maxRunning = 5`). A mission waiting on approval counts toward the 5.
- `dax.missionModel` defaults to `"sonnet"`. `dax.missionTimeoutMinutes` defaults to 30, clamped to 5…240.
- Mission folders are `<dax.workdir>/missions/<yyyy-MM-dd>-<slug>/`.
- Card chips: QUEUED, ACT, WAIT, DONE, FAULT, ENDED, INT. The MISSIONS header reads `"\(running) RUNNING · \(finished) FINISHED"`.
- VOICE's button reads **NEW CONVO**, and the menu item reads **New Conversation**.
- The server binds to 127.0.0.1 only. Each endpoint has its own random bearer token, made at each launch.
- Ready Room never writes to `~/repos/dax/.claude/settings.json`. In Claude Code an `ask` rule beats an `allow` rule, so writes inside a mission's folder are approved by Ready Room answering the stdio permission prompt, not by `--allowedTools`.
- Nothing leaves the Mac without Josh's yes. Missions never get Dax's mission tools.

## Review Focus

1. **An issue body too long for a URL** (GitHub refuses links past roughly 8 KB). `issue_link` writes the body to `issue-body.md` in the mission's folder and returns a link with only the title and labels, plus the file. Tested in Task 6.
2. **Two missions with the same title on the same day.** The second folder gets a `-2` suffix and never shares a folder with the first. Tested in Task 1.
3. **A missing, empty or corrupt `missions.json`** after a hand edit or a crash mid-write. Ready Room starts with no cards, keeps the bad file as `missions.json.bad`, and doesn't crash. Tested in Task 1.
4. **Dax uses an id that doesn't exist** because she misheard or the card was closed. The tool replies with an error naming the current ids, and nothing else changes. Tested in Task 6.
5. **A permission request from a mission that was cancelled, closed or timed out.** It gets a no, and the card doesn't change. Tested in Task 4.

---

### Task 1: Mission records, folders and the store

**Files:**
- Create: `Sources/AwayMission.swift`, `Sources/MissionStore.swift`
- Test: `tests/AwayMissionTests.swift`
- Modify: `tests/run.sh`, `tests/main.swift`

**Interfaces:**
- Produces:
  - `enum AwayStatus: String, Codable { case queued, running, waiting, done, fault, ended, interrupted }`, with:
    - `var code: String`: QUEUED, ACT, WAIT, DONE, FAULT, ENDED, INT
    - `var isLive: Bool`: true for queued, running and waiting
  - `struct MissionLink: Codable, Equatable { let label: String; let target: String }`. `target` is an http(s) URL or an absolute path.
  - `struct MissionResult: Codable, Equatable { let summary: String; let links: [MissionLink]; let assumptions: [String] }`
  - `struct AwayMission: Codable, Equatable, Identifiable`, with these fields:
    - `let id: String` ("M1", "M2", …, never reused)
    - `let title, description, brief, folder: String`
    - `var sessionID: String?`
    - `var status: AwayStatus`
    - `let started: Date`
    - `var finished: Date?`
    - `var result: MissionResult?`
    - `var error: String?`
    - `var seen: Bool`
    - `var reported: Bool`
    - `var held: [String]`
  - `struct MissionFile: Codable, Equatable { var nextNumber: Int; var missions: [AwayMission] }`, with `static let empty = MissionFile(nextNumber: 1, missions: [])`
  - `struct MissionStore { static let standard: MissionStore; let url: URL }`, with:
    - `func load() -> MissionFile`
    - `func save(_ file: MissionFile) throws`
    - `static func restarted(_ file: MissionFile) -> MissionFile`
  - `enum MissionFolder { static func path(root: String, title: String, on date: Date, exists: (String) -> Bool) -> String }`

- [ ] **Step 1: Write the failing tests** in `tests/AwayMissionTests.swift`:

```swift
func testStoreRoundTrips()        // save then load gives an equal MissionFile (dates ISO-8601)
func testStoreMissingIsEmpty()    // check(store.load() == .empty, ...)
func testStoreCorruptMovesAside() // write "{not json" → load() == .empty, and url + ".bad" exists with the old bytes; same for an empty file
func testRestartInterruptsLive()  // queued, running, waiting → .interrupted; done/fault/ended unchanged; held kept
func testFolderSlug()             // path(root: "/r", title: "Acme SSO: feature request!", on: 2026-12-05) == "/r/2026-12-05-acme-sso-feature-request"
func testFolderCollision()        // exists returns true for the first → "/r/2026-12-05-acme-sso-feature-request-2"; first two taken → "-3"
func testFolderEmptySlug()        // title "!!!" → "/r/2026-12-05-mission"
func testStatusCodes()            // AwayStatus.allCases codes in order: ["QUEUED","ACT","WAIT","DONE","FAULT","ENDED","INT"]
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: it fails to compile, because `MissionStore` and the other types aren't defined yet.
- [ ] **Step 3: Implement.**
  - The slug: lowercase ASCII letters and digits, any other run of characters becomes one `-`, trimmed, at most 40 characters, `"mission"` if empty. Make `AwayStatus` `CaseIterable`.
  - The store writes atomically with `.prettyPrinted, .sortedKeys` and ISO-8601 dates, the same as `DaxSessionStore`. A missing file loads as `.empty`. A file that won't decode, including an empty one, is moved to `missions.json.bad` (replacing an older `.bad`) and loads as `.empty`.
  - `standard` is `~/.config/ready-room/missions.json`.
- [ ] **Step 4: Run** `bash tests/run.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: away mission records, folders and store`.

### Task 2: A mission run's rules, arguments and result

**Files:**
- Create: `Sources/MissionRun.swift` (only the pure parts in this task)
- Modify: `Sources/AwayMission.swift`, adding `MissionResult.parse`
- Test: `tests/MissionRunTests.swift`

**Interfaces:**
- Consumes: `MissionResult`, `MissionLink` (Task 1).
- Produces:
  - `static func MissionResult.parse(_ reply: String) -> MissionResult`
  - `enum MissionRules { static func text(folder: String) -> String }`
  - `enum MissionArguments`, with:
    - `static let disallowed = ["AskUserQuestion", "mcp__plugin_voicemode_voicemode__converse", "mcp__plugin_voicemode_voicemode__service"]`
    - `static func make(resume: String?, model: String, rules: String, allow: [String], mcpConfig: String) -> [String]`
  - `static func MissionPrompt.first(brief: String, folder: String) -> String`, and `static let MissionPrompt.restarted = "Ready Room restarted while you were working. Carry on where you left off."`

- [ ] **Step 1: Write the failing tests:**

```swift
func testResultParsesTaggedBlock()  // reply ending in ```mission-result\n{"summary":"FR drafted","links":[{"label":"Create issue","target":"https://github.com/fleetdm/fleet/issues/new?title=x"}],"assumptions":["No Gong snippet found"]}\n``` → those exact values
func testResultUsesLastBlock()      // two mission-result blocks → the last one wins
func testResultFallsBack()          // no block → summary == last non-empty line of the reply, links == [], assumptions == []
func testResultBadJSONFallsBack()   // a block with invalid JSON → same fallback as no block
func testRulesNameTheFolder()       // MissionRules.text(folder: "/r/m1") contains "/r/m1", "issue_link", "mission-result"
func testArgumentsShape()           // make(resume: nil, model: "sonnet", rules: "R", allow: ["A","B"], mcpConfig: "/t/c.json") ==
                                    // ["-p","--input-format","stream-json","--output-format","stream-json","--verbose","--include-partial-messages",
                                    //  "--permission-prompt-tool","stdio","--model","sonnet","--append-system-prompt","R",
                                    //  "--allowedTools","A,B","--disallowedTools", MissionArguments.disallowed.joined(separator: ","),
                                    //  "--mcp-config","/t/c.json"]
func testArgumentsResume()          // resume: "s-9" appends ["--resume","s-9"]
func testFirstPromptHasFolder()     // first(brief: "Draft the FR", folder: "/r/m1") == "Draft the FR\n\nYour folder: /r/m1"
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: compile failure.
- [ ] **Step 3: Implement.** `MissionRules.text(folder:)` is exactly this copy, with the folder filled in:

```
You are an away mission for Dax, Josh's assistant. Nobody can answer questions while you work: never ask, and never wait for an answer. When something is unclear, make the sensible call and note it as an assumption.
- Work only toward the brief. Save anything you write in your folder: {folder}
- Find the customer's label with the tools you have. For call evidence, use the gong-snippet skill.
- Never send, post, file, schedule or push anything. Prepare drafts and links instead.
- To build a pre-filled GitHub issue link, call the issue_link tool. Don't run code to encode it.
- When you're done, end your reply with a fenced block tagged mission-result holding JSON: {"summary": "<one line>", "links": [{"label": "<short>", "target": "<URL or absolute path>"}], "assumptions": ["<each call you made>"]}
```

  Decision: the result comes from this tagged block, not `--json-schema`. Its interaction with stream-json input isn't verified, and the spec allows this fallback.
- [ ] **Step 4: Run** `bash tests/run.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: mission rules, arguments and result parsing`.

### Task 3: Ready Room approves writes inside a mission's folder

**Files:**
- Create: `Sources/MissionPaths.swift`
- Test: `tests/MissionPathsTests.swift`

**Interfaces:**
- Consumes: `PermissionRequest` and `JSONValue` (`Sources/ClaudeControl.swift`).
- Produces: `enum MissionPaths { static func autoApproves(_ request: PermissionRequest, folder: String) -> Bool }`

- [ ] **Step 1: Write the failing tests.** Each uses a real temp folder made by the test:

```swift
func testWriteInsideApproves()          // Write file_path "<folder>/draft.md" → true
func testEditAndMultiEditInside()       // Edit and MultiEdit file_path inside → true
func testNotebookInside()               // NotebookEdit notebook_path inside → true
func testOutsideAsks()                  // Write "/tmp/x.md" → false; "<folder>-other/x.md" (shared prefix) → false
func testDotDotEscapeAsks()             // "<folder>/../escape.md" → false
func testSymlinkEscapeAsks()            // <folder>/link → /tmp; Write "<folder>/link/x.md" → false
func testRelativePathAsks()             // "draft.md" → false
func testOtherToolsAsk()                // Bash, WebFetch, any mcp__ tool, with a path in their input → false
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: compile failure.
- [ ] **Step 3: Implement.**
  - Only `Write`, `Edit` and `MultiEdit` (`file_path`) and `NotebookEdit` (`notebook_path`) qualify, and the path must be absolute.
  - Resolve symlinks on the deepest existing ancestor, then append the rest and standardize. Resolve `folder` the same way.
  - The path is inside when it equals the folder or starts with the folder plus `/`.
- [ ] **Step 4: Run** `bash tests/run.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: approve mission writes inside its own folder`.

### Task 4: `MissionControl`: lifecycle, queue, approvals

**Files:**
- Create: `Sources/MissionControl.swift`
- Test: `tests/MissionControlTests.swift`, with a `FakeMissionAgent` and a `MissionRig` like `CommsRig`

**Interfaces:**
- Consumes:
  - Tasks 1–3
  - `ClaudeTurn` and `ClaudeRunError` (`ClaudeRunner.swift`)
  - `PermissionEvent` and `TurnProgress`
  - `ToolStatus.line(_ calls: [ToolCall]) -> String?`
- Produces:

```swift
protocol MissionAgent: AnyObject {
    func run(id: String, prompt: String, resume: String?, folder: String,
             permissions: @escaping @MainActor (PermissionEvent) -> Void,
             progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn
    func answer(id: String, _ request: PermissionRequest, allow: Bool)
    func cancel(id: String)
    func cancelAll()
}
enum StartOutcome: Equatable { case running(String), queued(String, ahead: Int) }
enum MessageOutcome: Equatable { case sent, held, unknown }

@MainActor final class MissionControl: ObservableObject {
    static let maxRunning = 5
    @Published private(set) var missions: [AwayMission]
    @Published private(set) var activity: [String: String]                 // id → status line
    @Published private(set) var questions: [String: [PermissionRequest]]   // id → oldest first
    init(agent: MissionAgent, store: MissionStore, root: String,
         now: @escaping () -> Date = Date.init, exists: @escaping (String) -> Bool = { FileManager.default.fileExists(atPath: $0) })
    var needsAttention: Bool          // any .waiting, or (.done or .fault) with !seen
    var headerLabel: String           // "N RUNNING · M FINISHED"; running = isLive
    func start(title: String, description: String, brief: String) -> StartOutcome
    func message(id: String, text: String) -> MessageOutcome
    func cancel(id: String) -> Bool
    func close(id: String)            // finished only; removes the card, keeps the folder
    func resume(id: String)           // .fault, .ended or .interrupted → runs again, or queues
    func acknowledge(id: String)      // seen = true
    func approve(id: String)
    func deny(id: String)
    func briefingLines() -> [String]
    func markReported()
    func shutdown()                   // denies every open question, cancelAll(), saves
}
```

- [ ] **Step 1: Write the failing tests.** The fake agent records calls and lets a test emit events and finish a run:

```swift
func testStartRunsAndCreatesFolder()    // start → .running("M1"); status .running; folder created under root; agent.run prompt == MissionPrompt.first(...)
func testSixthIsQueued()                // 5 running; 6th → .queued("M6", ahead: 0); 7th → ahead: 1; finishing one starts M6 (FIFO)
func testWaitingCountsTowardFive()      // 5 runs, one .waiting → a 6th is still queued
func testDoneWithResult()               // run returns a reply with a mission-result block → .done, result set, finished set, seen false, needsAttention true
func testFaultOnError()                 // run throws ClaudeRunError.failed("boom") → .fault, error "boom"
func testTimeoutIsFault()               // throws ClaudeRunError.timedOut(1800) → .fault, error "Stopped after 30 min"
func testCancelEnds()                   // cancel("M1") → true, agent.cancel(id:) called, .ended; cancel("M9") → false
func testActivityFromTools()            // progress .tools([ToolCall(name: "Read", input: ...)]) → activity["M1"] == ToolStatus.line(...); cleared at the end
func testWriteInFolderAutoApproved()    // asked Write inside folder → agent.answer(allow: true), status stays .running, no question stored
func testOtherQuestionWaits()           // asked Bash → .waiting, questions["M1"].count == 1; approve("M1") → allow true, back to .running
func testDenyAnswersNo()                // deny("M1") → allow false
func testLateQuestionGetsNo()           // after cancel, an .asked event for M1 → answered allow false, status stays .ended
func testHeldMessageSentAfterRun()      // message while running → .held; run ends .done → a new run resumes sessionID with the held text, held cleared
func testMessageFinishedResumes()       // message on .done → .sent; run(resume: sessionID, prompt: text)
func testMessageUnknown()               // message("M9") → .unknown
func testResumeInterrupted()            // store has an .interrupted mission → resume → run(resume: its session, prompt: MissionPrompt.restarted)
func testCloseOnlyFinished()            // close on .running does nothing; on .done removes it; folder still exists
func testPersistsEveryChange()          // after start, approve and finish, store.load() matches missions
func testBriefingLines()                // running → "M1 Acme FR: running, READING SLACK"; done && !reported → "M2 Globex script: finished (new): <summary>"; after markReported the done line drops "(new)"
func testHeader()                       // 2 live + 3 finished → "2 RUNNING · 3 FINISHED"
func testShutdownDeniesAndCancels()     // open question → answered false; agent.cancelAll() called
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: compile failure.
- [ ] **Step 3: Implement.**
  - Ids come from `MissionFile.nextNumber`.
  - Save through the store after every change.
  - Take `sessionID` from `turn.sessionID ?? turn.result?.sessionID`.
  - The reply for parsing is `turn.result?.text ?? turn.streamedText`.
  - A question for a mission that isn't `.running` or `.waiting` is answered no straight away.
  - Load with `MissionStore.restarted(store.load())` in `init`.
- [ ] **Step 4: Run** `bash tests/run.sh`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: MissionControl runs, queues and approves away missions`.

### Task 5: `MissionRunner` and the config keys

**Files:**
- Modify: `Sources/MissionRun.swift`, adding `final class MissionRunner: MissionAgent`
- Modify: `Sources/DaxConfig.swift`
- Test: `tests/CommsSupportTests.swift`, next to the other `DaxConfig(json:)` tests

**Interfaces:**
- Consumes:
  - `MissionAgent` (Task 4)
  - `MissionArguments` and `MissionRules` (Task 2)
  - `ClaudeProcess(executable:arguments:workdir:prompt:timeout:permissions:progress:)`
  - `ClaudeRunner.resolve(configured:home:isExecutable:loginShell:)`
- Produces:
  - In `DaxConfig`:
    - `var missionModel = "sonnet"`
    - `var missionTimeoutMinutes: Double = 30`
    - `var missionAllow: [String] = DaxConfig.defaultMissionAllow`
    - `static let defaultMissionAllow: [String]`
  - `MissionRunner(config: DaxConfig, missionConfig: @escaping (_ folder: String) -> String?)`, which returns the path to a per-run MCP config for `issue_link`, or nil while the server is down

- [ ] **Step 1: Write the failing config tests:**

```swift
func testMissionDefaults()   // missionModel "sonnet", missionTimeoutMinutes 30, missionAllow == defaultMissionAllow
func testMissionKeysParse()  // json {"missionModel":"opus","missionTimeoutMinutes":2,"missionAllow":["X"]} → "opus", 5 (clamped), ["X"]
func testMissionTimeoutCap() // 999 → 240
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: compile failure.
- [ ] **Step 3: Implement the keys.** Fill `defaultMissionAllow` from a live capture:
  - Run `cd ~/repos/dax && echo '{"type":"user","message":{"role":"user","content":"hi"}}' | claude -p --input-format stream-json --output-format stream-json --verbose`.
  - Read the `tools` array in the `system`/`init` event.
  - Keep only the read-only tools these missions use:
    - Gong transcripts and search
    - GitHub issue and label reads
    - Slack reads and search
    - Salesforce, Pylon and Fleet reads
    - MacWhisper
    - `Skill`
    - `mcp__ready-room-mission__issue_link`
    - `Bash(python3 <absolute path to gong-snippet's scripts/gong_link.py>:*)`
  - Don't include `python3 -c` or any send, create, update, schedule or delete tool.
  - Put a comment above the list naming the capture date.
- [ ] **Step 4: Implement `MissionRunner`.**
  - Keep one `ClaudeProcess` per mission id, created with:
    - `workdir: config.workdir`
    - `timeout: config.missionTimeoutMinutes * 60`
    - `MissionArguments.make(resume:model:rules: MissionRules.text(folder:) allow: config.missionAllow mcpConfig:)`
  - Hop events to the main actor the way `ClaudeRunner.send` does.
  - When `missionConfig(folder)` is nil, throw `ClaudeRunError.failed("Mission tools are offline")`.
  - VoiceMode's tool sounds: Josh's are off globally (`~/.voicemode/soundfonts-disabled` exists), so nothing is needed here. Task 9 confirms missions play no sounds.
- [ ] **Step 5: Run** `bash tests/run.sh` and the CI compile (`swiftc ... Sources/*.swift`). Expected: all pass, and it compiles.
- [ ] **Step 6: Commit** `feat: MissionRunner and mission config keys`.

### Task 6: The MCP server and its tools

**Files:**
- Create:
  - `Sources/MCPHTTP.swift`: the pure HTTP and JSON-RPC parts
  - `Sources/MissionTools.swift`: the tool definitions, handlers and `IssueLink`
  - `Sources/MissionServer.swift`: the `NWListener` wiring, kept out of `tests/run.sh`
- Test: `tests/MCPHTTPTests.swift`, `tests/MissionToolsTests.swift`

**Interfaces:**
- Consumes: `MissionControl` (Task 4).
- Produces:
  - `enum HTTPParse: Equatable { case incomplete, invalid, request(method: String, path: String, headers: [String: String], body: Data, consumed: Int) }`, with `static func parse(_ buffer: Data) -> HTTPParse`. Header names are lowercased.
  - `struct MCPTool { let name: String; let description: String; let schema: [String: Any] }`
  - `enum MCPRouter { static func reply(to body: Data, tools: [MCPTool], call: (String, [String: Any]) async -> (text: String, isError: Bool)) async -> Data? }`. It returns nil for a notification.
  - `enum MissionTools`, with:
    - `static let dax: [MCPTool]`: `start_mission`, `list_missions`, `message_mission`, `cancel_mission`
    - `static let mission: [MCPTool]`: `issue_link`
    - `@MainActor static func callDax(_ name: String, _ args: [String: Any], control: MissionControl) -> (text: String, isError: Bool)`
    - `static func callMission(_ name: String, _ args: [String: Any], folder: (String) -> String?) -> (text: String, isError: Bool)`
  - `enum IssueLink { static let maxURL = 8000; static func make(repo: String, title: String, body: String, labels: [String], folder: String) -> (url: String, bodyFile: String?) }`
  - `final class MissionServer`, with:
    - `init(control: MissionControl)`
    - `func start() throws -> String`, returning the path to Dax's 0600 temp config file
    - `func missionConfig(for folder: String) -> String?`, which makes a run token mapped to `folder` and writes a 0600 temp config for it. It returns nil while the server is stopped.
    - `func stop()`
- Server names: `ready-room` for Dax and `ready-room-mission` for missions, so the tools appear as `mcp__ready-room__start_mission` and `mcp__ready-room-mission__issue_link`.

- [ ] **Step 1: Write the failing tests:**

```swift
func testParseWholeRequest()      // "POST /dax HTTP/1.1\r\nContent-Length: 2\r\nAuthorization: Bearer t\r\n\r\n{}" → .request(method "POST", path "/dax", headers["authorization"] == "Bearer t", body "{}")
func testParseIncomplete()        // body shorter than Content-Length → .incomplete; headers not finished → .incomplete
func testParseInvalid()           // "garbage\r\n\r\n" → .invalid
func testInitialize()             // {"jsonrpc":"2.0","id":1,"method":"initialize",...} → result.protocolVersion echoes the request's, capabilities.tools exists, serverInfo.name "ready-room"
func testNotificationNoReply()    // "notifications/initialized" → nil
func testToolsList()              // tools/list → names ["start_mission","list_missions","message_mission","cancel_mission"], each with inputSchema
func testToolsCallRoutes()        // tools/call start_mission → content[0].text == the handler's text; isError false
func testUnknownMethod()          // → error.code == -32601
func testStartMissionTool()       // callDax("start_mission", {title, description, brief}) → text JSON {"id":"M1","status":"running"}
func testListMissionsTool()       // → JSON array with id, title, status code, activity, minutes, summary, links
func testUnknownIdTool()          // message_mission {"id":"M9","message":"x"} → isError true, text "No mission M9. Current: M1."
func testMissingArgTool()         // start_mission without brief → isError true, text names "brief"
func testIssueLinkEncodes()       // repo "fleetdm/fleet", title "A & B", labels [":product","customer-acme"] → URL percent-encodes, labels joined by ","
func testIssueLinkTooLong()       // a 10 KB body → URL has no body param, bodyFile == "<folder>/issue-body.md" with the body
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: compile failure.
- [ ] **Step 3: Implement the pure parts.**
  - Tool schemas: every property is a string except `labels`, which is a string array. Required fields:
    - `start_mission`: `title` (description says 40 characters at most), `description` and `brief`
    - `message_mission`: `id` and `message`
    - `cancel_mission`: `id`
    - `issue_link`: `repo`, `title`, `body` and `labels`
  - A mission's folder for `issue_link` comes from the request's bearer token. Each run gets its own mission token, which maps to its folder. Without one, use the `missions` root.
- [ ] **Step 4: Implement `MissionServer`.**
  - An `NWListener` on port 0, with `requiredLocalEndpoint` set to `127.0.0.1`.
  - `POST /dax` with the Dax token, and `POST /mission` with a run's token, return 200 with `application/json`.
  - A notification returns 202.
  - A wrong or missing token returns 401, another path 404, and `GET` 405.
  - Tool calls for `/dax` hop to the main actor.
  - Config file JSON: `{"mcpServers":{"<name>":{"type":"http","url":"http://127.0.0.1:<port>/<path>","headers":{"Authorization":"Bearer <token>"}}}}`.
  - `CommsController` (Task 7) passes `server.missionConfig(for:)` as `MissionRunner`'s `missionConfig`.
- [ ] **Step 5: Run** `bash tests/run.sh` and the CI compile. Expected: all pass, and it compiles.
- [ ] **Step 6: Commit** `feat: local MCP server with Dax's mission tools and issue_link`.

### Task 7: Wire Dax to her missions

**Files:**
- Modify: `Sources/ClaudeRunner.swift`, `Sources/CommsController.swift`, `Sources/DaxBriefing.swift`, `Sources/main.swift` (quit)
- Test: `tests/CommsSupportTests.swift` (where `ClaudeRunner.arguments` is tested today) and `tests/DaxBriefingTests.swift`

**Interfaces:**
- Consumes: `MissionControl`, `MissionServer`, `MissionRunner`.
- Produces:
  - `ClaudeRunner.arguments(resume: String?, spokenStyle: String, missions: String?) -> [String]`, where `missions` is the Dax config path
  - `static let ClaudeRunner.missionGuide: String`
  - `DaxBriefing.missions: [String]?`
  - `CommsController.missions: MissionControl`

- [ ] **Step 1: Write the failing tests:**

```swift
func testArgumentsWithMissions()     // missions: "/t/d.json" adds "--mcp-config","/t/d.json","--allowedTools",
                                     // "mcp__ready-room__start_mission,mcp__ready-room__list_missions,mcp__ready-room__message_mission,mcp__ready-room__cancel_mission",
                                     // and the --append-system-prompt value == spokenStyle + "\n\n" + missionGuide
func testArgumentsWithoutMissions()  // missions: nil → exactly today's arguments
func testBriefingMissionsBlock()     // missions ["M1 Acme FR: running, READING SLACK"] → text has "Away missions:" then "- M1 Acme FR: running, READING SLACK" before "</ready-room>"
func testBriefingNoMissions()        // nil or [] → no "Away missions:" line
```

- [ ] **Step 2: Run** `bash tests/run.sh`. Expected: compile failure.
- [ ] **Step 3: Implement.** `missionGuide` is exactly:

```
Away missions: for anything that will take more than about a minute, like a feature request or bug report from a call, research, or building a script or workflow, send an away mission with start_mission instead of doing it yourself. Write the brief so the away team needs nothing else: the customer, which call or thread, and what to produce. Then tell Josh in one sentence what you sent. If he says "make that an away mission" or "do it now, I'll wait", do that. When he asks about a mission, check list_missions. Missions in the briefing marked "(new)" just finished: mention them briefly.
```

  - Decision: this guide goes in the appended system prompt, not in `~/repos/dax/CLAUDE.md` as the spec suggested. That keeps it in this repo and in step with the tools, and Ready Room writes nothing in Dax's folder except mission folders.
  - `CommsController.init` builds `MissionControl(agent: MissionRunner(...), store: .standard, root: cfg.workdir + "/missions")` and starts `MissionServer`. If `start()` throws, Dax runs without missions (`missions: nil`), and the error is logged with `NSLog`.
  - The briefing closure adds `missions.briefingLines()`, then calls `markReported()`.
  - `applicationWillTerminate` calls `missions.shutdown()` and `server.stop()`.
- [ ] **Step 4: Run** `bash tests/run.sh` and the CI compile. Expected: all pass, and it compiles.
- [ ] **Step 5: Commit** `feat: Dax starts and checks away missions`.

### Task 8: Cards replace the conversation rows

**Files:**
- Modify:
  - `Sources/CommsMissionsView.swift`: cards
  - `Sources/CommsSidePanelViews.swift`: button, wiring
  - `Sources/CommsSection.swift`: the attention light
  - `Sources/CommsModel.swift`: remove #8's mission state
  - `Sources/CommsMission.swift`: drop `CommsMission`, keep `MissionStatus` and `missionTitle` for exchanges
  - `Sources/main.swift`: menu
  - `tools/comms/main.swift`
  - `README.md`, `Resources/config.example.json`
- Test: `tests/CommsModelTests.swift`

**Interfaces:**
- Consumes: `MissionControl` (`missions`, `activity`, `questions`, `needsAttention`, `headerLabel`, `close`, `acknowledge`, `approve`, `deny`, `resume`) and `CommsController.missions` (Task 7).
- Produces:
  - `CommsModel.newConversation()`, renamed back from `newMission()`
  - `CommsController.openMissions()`
  - `func awayHex(_ status: AwayStatus, _ t: Theme) -> String`
  - `struct MissionCard: View`
  - `CommsMissionsSection(theme:missions:rail:)`

- [ ] **Step 1: Update the tests.**
  - Remove #8's seven mission tests:
    - `testTurnsOfOneConversationShareAMission`
    - `testNewMissionKeepsThePastOne`
    - `testNewMissionMidTurnEndsIt`
    - `testMissionFollowsItsLatestStep`
    - `testNewDayStartsANewMission`
    - `testOneMissionAcrossDaysWhenNotDaily`
    - `testMissionsKeepTheNewest`
  - Rename `newMission()` back to `newConversation()` at its call sites.
  - Keep the exchange status tests.
- [ ] **Step 2: Remove** `CommsExchange.mission`, `missions`, `openMission`, `joinMission`, `CommsMission`, and `stage(...)`'s `missions:` and `openMission:` parameters. Run `bash tests/run.sh`. Expected: all pass.
- [ ] **Step 3: Build the card.**
  - The rows follow the spec's sketch:
    - Row 1: chip, title, then elapsed time or ×.
    - Row 2: description.
    - Row 3, by status:
      - running: `activity` with `WorkingSweep`
      - waiting: the oldest question's label with APPROVE and DENY
      - done: link pills, plus "N ASSUMPTIONS", which shows them in `.help` and on click
      - fault: the error, with RESUME
      - interrupted or ended: RESUME
      - queued: `"WAITING FOR A FREE BAY"`
  - Clicking anywhere on the card calls `acknowledge`. A URL link opens with `NSWorkspace.shared.open`, and a path with `NSWorkspace.shared.activateFileViewerSelecting`.
  - Blinking: a `TimelineView(.periodic(from: .now, by: 0.6))` alternates the chip's opacity between 1 and 0.35 while it's `.waiting`, or `.done` or `.fault` and not seen.
  - Chip colors come from `awayHex`: running `pillNext`, waiting `warn`, done and ended `dim`, fault `alert`, queued and interrupted `labelHi`.
- [ ] **Step 4: Wire it up.**
  - VOICE's button becomes `TodoPill(theme: t, label: "NEW CONVO") { comms.newConversation() }`, and the menu item becomes `"New Conversation"` with `#selector(newConversation)`.
  - The header is `missions.headerLabel`.
  - The COMMS row shows a blinking `warn` dot while `needsAttention` is true and the side panel isn't showing, or Dax is set to the flyout. Clicking it calls `openMissions()`, which shows the side panel even in flyout mode until it's dismissed.
- [ ] **Step 5: Renders.**
  - `tools/comms` stages a `MissionControl` with a fake agent showing cards in each state, and five cards at once.
  - Render with `build/comms Resources/Fonts <out>`, crop the side panel, and Read the PNGs.
  - Expected:
    - three rows per card
    - × only on finished cards
    - APPROVE and DENY fit
    - five cards fit above LOG's 120 pt minimum
- [ ] **Step 6: Docs.** Add an "Away missions" part to the README's COMMS section, and add `missionModel`, `missionTimeoutMinutes` and `missionAllow` to the config table and to `config.example.json`.
- [ ] **Step 7: Run** `bash tests/run.sh`, the CI compile and the macro grep. Expected: all pass.
- [ ] **Step 8: Commit** `feat: away mission cards replace conversation rows; NEW CONVO is back`.

### Task 9: Live check and PR

- [ ] **Step 1: MCP handshake, live.** Run Ready Room's server from a debug build. Then pipe a stream-json turn asking Dax to call `list_missions` into `claude -p --mcp-config <dax config> --allowedTools mcp__ready-room__list_missions`. Expected: a `tool_use` for `mcp__ready-room__list_missions`, and a result with no permission prompt.
- [ ] **Step 2: One real mission.** Start one with a small brief, for example "Summarize the open issues labeled customer-<any real label> on fleetdm/fleet into findings.md." Expected:
  - The card goes ACT, then DONE.
  - `findings.md` is in its folder, written without a prompt.
  - The result link opens the file.
  - No reads blinked for approval.
- [ ] **Step 3: Restart.** Quit Ready Room mid-mission and relaunch. Expected: the card shows INT, and RESUME finishes it.
- [ ] **Step 4:** Run `bash tests/run.sh`, the CI compile, and `./install.sh </dev/null`.
- [ ] **Step 5: Open the PR** on kc9wwh/ready-room, without merging. Include a voice test plan for Josh:
  - "Turn the <customer> call into a feature request" becomes a mission, and Dax says one line. No tool sounds play from the mission.
  - The card blinks with the create-issue link, and the issue isn't filed.
  - Ask "how's the <customer> FR coming?"
  - Two missions at once.
  - Approving a write outside the folder.
  - ×.
  - NEW CONVO leaves the cards alone.
