import Foundation

let missionControlTests: [(String, () throws -> Void)] = [
    ("testStartRunsAndCreatesFolder", testStartRunsAndCreatesFolder),
    ("testSessionKeptWhenItStarts", testSessionKeptWhenItStarts),
    ("testStaleResumeStartsOver", testStaleResumeStartsOver),
    ("testSixthIsQueued", testSixthIsQueued),
    ("testWaitingCountsTowardFive", testWaitingCountsTowardFive),
    ("testDoneWithResult", testDoneWithResult),
    ("testFaultOnError", testFaultOnError),
    ("testErrorResultIsFault", testErrorResultIsFault),
    ("testTimeoutIsFault", testTimeoutIsFault),
    ("testFolderFailureFaults", testFolderFailureFaults),
    ("testFolderFailureAnswersFailed", testFolderFailureAnswersFailed),
    ("testCancelEnds", testCancelEnds),
    ("testActivityFromTools", testActivityFromTools),
    ("testWriteInFolderAutoApproved", testWriteInFolderAutoApproved),
    ("testWriteInMissionsRootAutoApproved", testWriteInMissionsRootAutoApproved),
    ("testWriteOutsideMissionsRootWaits", testWriteOutsideMissionsRootWaits),
    ("testOtherQuestionWaits", testOtherQuestionWaits),
    ("testDenyAnswersNo", testDenyAnswersNo),
    ("testLateQuestionGetsNo", testLateQuestionGetsNo),
    ("testHeldMessageSentAfterRun", testHeldMessageSentAfterRun),
    ("testMessageFinishedResumes", testMessageFinishedResumes),
    ("testMessageUnknown", testMessageUnknown),
    ("testResumeInterrupted", testResumeInterrupted),
    ("testCloseOnlyFinished", testCloseOnlyFinished),
    ("testPersistsEveryChange", testPersistsEveryChange),
    ("testBriefingLines", testBriefingLines),
    ("testHeader", testHeader),
    ("testShutdownDeniesAndCancels", testShutdownDeniesAndCancels),
    ("testToggleCheckSaves", testToggleCheckSaves),
    ("testStartPicksLeader", testStartPicksLeader),
    ("testLoadGivesOldMissionsLeaders", testLoadGivesOldMissionsLeaders),
    ("testMissionAutoApprovesSavedRule", testMissionAutoApprovesSavedRule),
    ("testMissionApproveAlwaysNilWhenWithdrawn", testMissionApproveAlwaysNilWhenWithdrawn),
    ("testMissionApproveClearsMatchingQuestion", testMissionApproveClearsMatchingQuestion),
    ("testMissionAlwaysAllowHandsTheRequestOn", testMissionAlwaysAllowHandsTheRequestOn),
]

/// Records each run and holds it open until the test finishes or fails it.
@MainActor final class FakeMissionAgent: MissionAgent {
    struct Call: Equatable {
        let id: String
        let prompt: String
        let resume: String?
        let folder: String
        let briefFile: String
        let stardate: String
        let mode: MissionRunMode

        init(id: String, prompt: String, resume: String?, folder: String, briefFile: String, stardate: String,
             mode: MissionRunMode = .work) {
            self.id = id
            self.prompt = prompt
            self.resume = resume
            self.folder = folder
            self.briefFile = briefFile
            self.stardate = stardate
            self.mode = mode
        }
    }
    struct Answer: Equatable {
        let id: String
        let request: String
        let allow: Bool
    }
    private(set) var calls: [Call] = []
    private(set) var answers: [Answer] = []
    private(set) var cancelled: [String] = []
    private(set) var cancelledAll = false
    private var open: [String: CheckedContinuation<ClaudeTurn, Error>] = [:]
    private var emits: [String: @MainActor (PermissionEvent) -> Void] = [:]
    private var progresses: [String: @MainActor (TurnProgress) -> Void] = [:]

    func run(id: String, prompt: String, resume: String?, folder: String, briefFile: String, stardate: String, leader: String?,
             mode: MissionRunMode,
             permissions: @escaping @MainActor (PermissionEvent) -> Void,
             progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn {
        calls.append(Call(id: id, prompt: prompt, resume: resume, folder: folder, briefFile: briefFile, stardate: stardate, mode: mode))
        emits[id] = permissions
        progresses[id] = progress
        return try await withCheckedThrowingContinuation { open[id] = $0 }
    }
    func answer(id: String, _ request: PermissionRequest, allow: Bool) {
        answers.append(Answer(id: id, request: request.requestID, allow: allow))
    }
    func cancel(id: String) {
        cancelled.append(id)
        fail(id, ClaudeRunError.cancelled)
    }
    func cancelAll() {
        cancelledAll = true
        drain()
    }

    var openRuns: Int { open.count }
    func finish(_ id: String, _ turn: ClaudeTurn) { open.removeValue(forKey: id)?.resume(returning: turn) }
    func fail(_ id: String, _ error: Error) { open.removeValue(forKey: id)?.resume(throwing: error) }
    func emit(_ id: String, _ event: PermissionEvent) { emits[id]?(event) }
    func stream(_ id: String, _ p: TurnProgress) { progresses[id]?(p) }
    /// Ends every open run, so no continuation outlives its test.
    func drain() {
        for id in Array(open.keys) { fail(id, ClaudeRunError.cancelled) }
    }
}

@MainActor
struct MissionRig {
    let agent = FakeMissionAgent()
    let store = tempMissionStore()
    let root: String
    let clock = Box(at(2026, 12, 5, 9))
    let control: MissionControl

    init(preload: MissionFile? = nil, root: String? = nil, voices: [LeaderVoice] = []) {
        let dir = root ?? FileManager.default.temporaryDirectory.appendingPathComponent("mission-root-\(UUID().uuidString)").path
        self.root = dir
        if let preload { try? store.save(preload) }
        let clock = self.clock
        control = MissionControl(agent: agent, store: store, root: dir, voices: voices, now: { clock.value }, random: { _ in 0 })
    }

    func mission(_ id: String) -> AwayMission? { control.missions.first { $0.id == id } }
    func status(_ id: String) -> AwayStatus? { mission(id)?.status }

    /// Starts a mission and waits for its run to reach the agent.
    @discardableResult
    func launch(_ title: String = "Acme FR", brief: String = "Draft the FR") -> StartOutcome {
        let before = agent.calls.count
        let out = control.start(title: title, description: "From the call", brief: brief)
        if case .running = out { check(spin { agent.calls.count == before + 1 }, "run for \(title) didn't start") }
        return out
    }

    /// Lets the control's main-actor tasks run for a moment.
    func settle() { spin(0.05) { false } }
}

private let doneReply = """
Drafted.

```mission-result
{"summary":"FR drafted","links":[{"label":"Create issue","target":"https://github.com/fleetdm/fleet/issues/new?title=x"}],"assumptions":["No Gong snippet"]}
```
"""

private func bash(_ id: String) -> PermissionRequest {
    PermissionRequest(requestID: id, toolName: "Bash", toolUseID: "t-\(id)", detail: "ls", input: .object(["command": .string("ls")]))
}

func testStartRunsAndCreatesFolder() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        check(rig.launch() == .running("M1"), "outcome")
        guard let m = rig.mission("M1") else { return check(false, "no M1") }
        check(m.status == .running && m.title == "Acme FR" && m.brief == "Draft the FR", "mission \(m)")
        check(m.folder == "\(rig.root)/2026/12/05/acme-fr", "folder \(m.folder)")
        var dir: ObjCBool = false
        check(FileManager.default.fileExists(atPath: m.folder, isDirectory: &dir) && dir.boolValue, "folder not made")
        check(rig.agent.calls == [.init(id: "M1", prompt: MissionPrompt.first(brief: "Draft the FR", folder: m.folder),
                                        resume: nil, folder: m.folder,
                                        briefFile: "\(rig.root)/2026/12/05/80926.0-priya-okafor-acme-fr.md",
                                        stardate: "80926.0")],
              "calls \(rig.agent.calls)")
    }
}

func testSixthIsQueued() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        for n in 1...5 { check(rig.launch("T\(n)") == .running("M\(n)"), "M\(n) not running") }
        check(rig.control.start(title: "T6", description: "d", brief: "b") == .queued("M6", ahead: 0), "sixth")
        check(rig.control.start(title: "T7", description: "d", brief: "b") == .queued("M7", ahead: 1), "seventh")
        check(rig.status("M6") == .queued && rig.status("M7") == .queued && rig.agent.calls.count == 5, "queued ones ran")
        rig.agent.finish("M2", turn(doneReply, session: "s-M2"))
        check(spin { rig.agent.calls.count == 6 }, "M6 didn't start")
        check(rig.agent.calls.last?.id == "M6" && rig.status("M6") == .running && rig.status("M7") == .queued, "not FIFO")
    }
}

func testWaitingCountsTowardFive() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        for n in 1...5 { rig.launch("T\(n)") }
        rig.agent.emit("M1", .asked(bash("r1")))
        check(rig.status("M1") == .waiting, "M1 \(String(describing: rig.status("M1")))")
        check(rig.control.start(title: "T6", description: "d", brief: "b") == .queued("M6", ahead: 0), "waiting freed a slot")
    }
}

func testDoneWithResult() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        rig.clock.value = at(2026, 12, 5, 9, 20)
        rig.agent.finish("M1", turn(doneReply, session: "s-77"))
        check(spin { rig.status("M1") == .done }, "not done: \(String(describing: rig.status("M1")))")
        guard let m = rig.mission("M1") else { return check(false, "no M1") }
        check(m.result == MissionResult(summary: "FR drafted",
                                        links: [MissionLink(label: "Create issue", target: "https://github.com/fleetdm/fleet/issues/new?title=x")],
                                        assumptions: ["No Gong snippet"]), "result \(String(describing: m.result))")
        check(m.finished == at(2026, 12, 5, 9, 20) && m.sessionID == "s-77" && !m.seen && !m.reported, "mission \(m)")
        check(rig.control.needsAttention, "fresh result doesn't want attention")
        rig.control.acknowledge(id: "M1")
        check(!rig.control.needsAttention && rig.mission("M1")?.seen == true, "acknowledge")
    }
}

func testFaultOnError() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        rig.agent.fail("M1", ClaudeRunError.failed("boom"))
        check(spin { rig.status("M1") == .fault }, "not fault")
        check(rig.mission("M1")?.error == "boom" && rig.mission("M1")?.finished != nil, "error \(String(describing: rig.mission("M1")))")
        check(rig.control.needsAttention, "fault doesn't want attention")
    }
}

func testErrorResultIsFault() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        rig.agent.finish("M1", turn("Credit balance is too low", isError: true))
        check(spin { rig.status("M1") == .fault }, "error result not a fault: \(String(describing: rig.status("M1")))")
        check(rig.mission("M1")?.error == "Credit balance is too low", "error \(String(describing: rig.mission("M1")?.error))")
    }
}

func testTimeoutIsFault() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        rig.agent.fail("M1", ClaudeRunError.timedOut(1800))
        check(spin { rig.status("M1") == .fault }, "not fault")
        check(rig.mission("M1")?.error == "Stopped after 30 min", "error \(String(describing: rig.mission("M1")?.error))")
    }
}

func testFolderFailureFaults() throws {
    // The root is a file, so no folder can be made under it.
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("mission-root-file-\(UUID().uuidString)")
    try Data("x".utf8).write(to: file)
    onMain {
        let rig = MissionRig(root: file.path)
        _ = rig.control.start(title: "Acme FR", description: "d", brief: "b")
        rig.settle()
        check(rig.status("M1") == .fault && rig.agent.calls.isEmpty, "status \(String(describing: rig.status("M1"))), calls \(rig.agent.calls.count)")
        check(rig.mission("M1")?.error?.hasPrefix("Couldn't make its folder") == true, "error \(String(describing: rig.mission("M1")?.error))")
    }
}

/// Dax hears about a folder failure in start_mission's own answer, so the briefing doesn't announce it again.
func testFolderFailureAnswersFailed() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("mission-root-file-\(UUID().uuidString)")
    try Data("x".utf8).write(to: file)
    onMain {
        let rig = MissionRig(root: file.path)
        let outcome = rig.control.start(title: "Acme FR", description: "d", brief: "b")
        guard case .failed(let id, let reason) = outcome else { return check(false, "outcome \(outcome)") }
        let leader = rig.mission("M1")?.leader?.name ?? ""
        check(id == "M1" && reason == rig.mission("M1")?.error, "failed \(id) \(reason)")
        check(rig.control.briefingLines() == ["M1 Acme FR (\(leader)'s team): failed: \(reason)"], "lines \(rig.control.briefingLines())")
    }
}

func testCancelEnds() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        rig.agent.stream("M1", .tools([ToolCall(name: "Read", input: nil)]))
        check(rig.control.cancel(id: "M1"), "cancel refused")
        check(rig.agent.cancelled == ["M1"] && rig.status("M1") == .ended && rig.control.activity["M1"] == nil, "not ended")
        rig.settle()
        check(rig.status("M1") == .ended, "cancelled run became \(String(describing: rig.status("M1")))")
        check(!rig.control.cancel(id: "M1") && !rig.control.cancel(id: "M9"), "cancelled a finished or unknown mission")
    }
}

func testActivityFromTools() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        let calls = [ToolCall(name: "Read", input: .object(["file_path": .string("/r/notes.md")]))]
        rig.agent.stream("M1", .tools(calls))
        check(rig.control.activity["M1"] == ToolStatus.line(calls), "activity \(String(describing: rig.control.activity["M1"]))")
        rig.agent.stream("M1", .text("Reading."))
        check(rig.control.activity["M1"] == ToolStatus.line(calls), "text cleared the activity")
        rig.agent.finish("M1", turn(doneReply))
        check(spin { rig.status("M1") == .done }, "not done")
        check(rig.control.activity["M1"] == nil, "activity left over")
    }
}

func testWriteInFolderAutoApproved() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        let folder = rig.mission("M1")?.folder ?? ""
        let write = PermissionRequest(requestID: "r1", toolName: "Write", toolUseID: "t1", detail: "\(folder)/draft.md",
                                      input: .object(["file_path": .string("\(folder)/draft.md")]))
        rig.agent.emit("M1", .asked(write))
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: true)], "answers \(rig.agent.answers)")
        check(rig.status("M1") == .running && (rig.control.questions["M1"] ?? []).isEmpty, "it waited")
    }
}

/// A team's md brief sits at the missions folder's root, outside its own folder. Creating or editing it never
/// waits on the card, or the mission stalls for an approval that's really a formality.
func testWriteInMissionsRootAutoApproved() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        guard let brief = rig.agent.calls.first?.briefFile else { return check(false, "no call") }
        for (n, tool) in ["Write", "Edit"].enumerated() {
            let ask = PermissionRequest(requestID: "r\(n)", toolName: tool, toolUseID: "t\(n)", detail: brief,
                                         input: .object(["file_path": .string(brief)]))
            rig.agent.emit("M1", .asked(ask))
        }
        check(rig.agent.answers == [.init(id: "M1", request: "r0", allow: true), .init(id: "M1", request: "r1", allow: true)],
              "answers \(rig.agent.answers)")
        check(rig.status("M1") == .running && (rig.control.questions["M1"] ?? []).isEmpty, "it waited")
    }
}

/// The missions folder is the whole of what a team may write without asking. Outside it, a write still waits.
func testWriteOutsideMissionsRootWaits() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        let write = PermissionRequest(requestID: "r1", toolName: "Write", toolUseID: "t1", detail: "/tmp/x.md",
                                      input: .object(["file_path": .string("/tmp/x.md")]))
        rig.agent.emit("M1", .asked(write))
        check(rig.status("M1") == .waiting && rig.agent.answers.isEmpty, "didn't wait")
        check(rig.control.questions["M1"]?.first?.requestID == "r1", "question \(String(describing: rig.control.questions["M1"]))")
    }
}

func testOtherQuestionWaits() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.agent.emit("M1", .asked(bash("r1")))
        rig.agent.emit("M1", .asked(bash("r2")))
        check(rig.status("M1") == .waiting && rig.control.questions["M1"]?.map(\.requestID) == ["r1", "r2"], "not waiting")
        check(rig.control.needsAttention && rig.agent.answers.isEmpty, "answered on its own")
        rig.control.approve(id: "M1")
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: true)] && rig.status("M1") == .waiting, "first approve")
        rig.control.approve(id: "M1")
        check(rig.agent.answers.last == .init(id: "M1", request: "r2", allow: true) && rig.status("M1") == .running, "second approve")
        check((rig.control.questions["M1"] ?? []).isEmpty && !rig.control.needsAttention, "questions left")
        // Claude Code takes a question back.
        rig.agent.emit("M1", .asked(bash("r3")))
        rig.agent.emit("M1", .withdrawn(requestID: "r3"))
        check(rig.status("M1") == .running && (rig.control.questions["M1"] ?? []).isEmpty, "withdrawn question stayed")
    }
}

func testDenyAnswersNo() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.agent.emit("M1", .asked(bash("r1")))
        rig.control.deny(id: "M1")
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: false)] && rig.status("M1") == .running, "deny")
    }
}

func testLateQuestionGetsNo() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        _ = rig.control.cancel(id: "M1")
        rig.agent.emit("M1", .asked(bash("r9")))
        check(rig.agent.answers == [.init(id: "M1", request: "r9", allow: false)], "answers \(rig.agent.answers)")
        check(rig.status("M1") == .ended && (rig.control.questions["M1"] ?? []).isEmpty, "late question stored")
    }
}

func testHeldMessageSentAfterRun() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        check(rig.control.message(id: "M1", text: "Also check Slack") == .held, "not held")
        check(rig.mission("M1")?.held == ["Also check Slack"] && rig.agent.calls.count == 1, "held \(String(describing: rig.mission("M1")?.held))")
        rig.agent.finish("M1", turn(doneReply, session: "s-1"))
        check(spin { rig.agent.calls.count == 2 }, "held message not sent")
        check(rig.agent.calls[1].prompt == "Also check Slack" && rig.agent.calls[1].resume == "s-1", "call \(rig.agent.calls[1])")
        check(rig.mission("M1")?.held == [] && rig.status("M1") == .running, "held not cleared")
    }
}

func testMessageFinishedResumes() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.agent.finish("M1", turn(doneReply, session: "s-1"))
        check(spin { rig.status("M1") == .done }, "not done")
        check(rig.control.message(id: "M1", text: "Make it shorter") == .sent, "not sent")
        check(spin { rig.agent.calls.count == 2 }, "no second run")
        check(rig.agent.calls[1].prompt == "Make it shorter" && rig.agent.calls[1].resume == "s-1", "call \(rig.agent.calls[1])")
        check(rig.status("M1") == .running, "status \(String(describing: rig.status("M1")))")
    }
}

func testMessageUnknown() {
    onMain {
        let rig = MissionRig()
        check(rig.control.message(id: "M9", text: "x") == .unknown, "unknown id")
    }
}

func testResumeInterrupted() {
    onMain {
        var fresh = sampleMission("M2", .running)
        fresh.sessionID = nil
        let rig = MissionRig(preload: MissionFile(nextNumber: 3, missions: [sampleMission("M1", .running), fresh]))
        defer { rig.agent.drain() }
        check(rig.status("M1") == .interrupted && rig.status("M2") == .interrupted, "not interrupted at launch")
        rig.control.resume(id: "M1")
        check(spin { rig.agent.calls.count == 1 }, "no run")
        check(rig.agent.calls[0] == .init(id: "M1", prompt: MissionPrompt.restarted, resume: "s-M1", folder: "/r/2026-12-05-acme",
                                          briefFile: "\(rig.root)/2026/12/05/80926.0-priya-okafor-acme-sso-feature-request.md",
                                          stardate: "80926.0"),
              "call \(rig.agent.calls[0])")
        check(rig.status("M1") == .running, "status")
        // No conversation to resume: it starts over from the brief.
        rig.control.resume(id: "M2")
        check(spin { rig.agent.calls.count == 2 }, "no run for M2")
        check(rig.agent.calls[1].prompt == MissionPrompt.first(brief: "Draft the FR", folder: "/r/2026-12-05-acme")
              && rig.agent.calls[1].resume == nil, "call \(rig.agent.calls[1])")
        check(rig.launch("Next") == .running("M3"), "counter not kept")
    }
}

/// Quitting mid-run (the live check) left no session to resume, so RESUME started over. The session is kept as
/// soon as the run reports it.
func testSessionKeptWhenItStarts() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.agent.stream("M1", .session("s-early"))
        check(rig.mission("M1")?.sessionID == "s-early", "session \(String(describing: rig.mission("M1")?.sessionID))")
        check(rig.store.load().missions.first?.sessionID == "s-early", "session not saved")
        rig.control.shutdown()
        let after = MissionControl(agent: rig.agent, store: rig.store, root: rig.root)
        after.resume(id: "M1")
        check(spin { rig.agent.calls.count == 2 }, "no resumed run")
        check(rig.agent.calls.last?.resume == "s-early" && rig.agent.calls.last?.prompt == MissionPrompt.restarted,
              "call \(String(describing: rig.agent.calls.last))")
    }
}

/// Claude Code deletes old transcripts, so a month-old card can name a conversation that's gone. It starts over
/// from the brief, carrying what was said, instead of showing a fake DONE and failing the same way every time.
func testStaleResumeStartsOver() {
    onMain {
        let rig = MissionRig(preload: MissionFile(nextNumber: 3, missions: [sampleMission("M1", .done), sampleMission("M2", .fault)]))
        defer { rig.agent.drain() }
        let gone = ClaudeTurn(sessionID: nil, result: nil, streamedText: "", stderr: "No conversation found with session ID: s-M1")
        let brief = MissionPrompt.first(brief: "Draft the FR", folder: "/r/2026-12-05-acme")
        check(rig.control.message(id: "M1", text: "Add the Gong link") == .sent, "not sent")
        check(spin { rig.agent.calls.count == 1 } && rig.agent.calls[0].resume == "s-M1", "no resumed run")
        rig.agent.finish("M1", gone)
        guard (spin { rig.agent.calls.count == 2 }) else { return check(false, "didn't start over: \(rig.status("M1").map { "\($0)" } ?? "")") }
        check(rig.agent.calls[1].resume == nil && rig.agent.calls[1].prompt == brief + "\n\nAdd the Gong link",
              "call \(rig.agent.calls[1])")
        check(rig.status("M1") == .running && rig.mission("M1")?.sessionID == nil, "M1 \(String(describing: rig.mission("M1")))")
        // RESUME's "carry on" means nothing in a new conversation: just the brief.
        rig.control.resume(id: "M2")
        guard (spin { rig.agent.calls.count == 3 }) else { return check(false, "no M2 run") }
        rig.agent.finish("M2", ClaudeTurn(sessionID: nil, result: nil, streamedText: "", stderr: "No conversation found with session ID: s-M2"))
        check(spin { rig.agent.calls.count == 4 } && rig.agent.calls[3].prompt == brief && rig.agent.calls[3].resume == nil,
              "M2 call \(rig.agent.calls.last.map { "\($0)" } ?? "none")")
    }
}

func testCloseOnlyFinished() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        let folder = rig.mission("M1")?.folder ?? ""
        rig.control.close(id: "M1")
        check(rig.mission("M1") != nil, "closed a running mission")
        rig.agent.finish("M1", turn(doneReply))
        check(spin { rig.status("M1") == .done }, "not done")
        rig.control.close(id: "M1")
        check(rig.control.missions.isEmpty && rig.store.load().missions.isEmpty, "not closed")
        check(FileManager.default.fileExists(atPath: folder), "folder removed")
    }
}

func testPersistsEveryChange() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        check(rig.store.load().missions == rig.control.missions && rig.store.load().nextNumber == 2, "start not saved")
        rig.agent.emit("M1", .asked(bash("r1")))
        check(rig.store.load().missions.first?.status == .waiting, "waiting not saved")
        rig.control.approve(id: "M1")
        check(rig.store.load().missions.first?.status == .running, "approve not saved")
        rig.agent.finish("M1", turn(doneReply))
        check(spin { rig.status("M1") == .done }, "not done")
        check(rig.store.load().missions == rig.control.missions, "finish not saved")
        rig.control.acknowledge(id: "M1")
        check(rig.store.load().missions.first?.seen == true, "acknowledge not saved")
    }
}

func testBriefingLines() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch("Acme FR")
        rig.launch("Globex script")
        rig.agent.stream("M1", .tools([ToolCall(name: "mcp__claude_ai_Slack__slack_read_thread", input: nil)]))
        rig.agent.finish("M2", turn(doneReply))
        check(spin { rig.status("M2") == .done }, "not done")
        let n1 = rig.mission("M1")?.leader?.name ?? "", n2 = rig.mission("M2")?.leader?.name ?? ""
        check(rig.control.briefingLines() == ["M1 Acme FR (\(n1)'s team): running, READING SLACK",
                                              "M2 Globex script (\(n2)'s team): finished (new): FR drafted"],
              "lines \(rig.control.briefingLines())")
        rig.control.markReported()
        check(rig.control.briefingLines().last == "M2 Globex script (\(n2)'s team): finished: FR drafted",
              "after report \(rig.control.briefingLines())")
        check(rig.store.load().missions.last?.reported == true, "reported not saved")
    }
}

func testHeader() {
    onMain {
        check(MissionRig().control.headerLabel == "0 RUNNING · 0 FINISHED", "empty header")
        let rig = MissionRig(preload: MissionFile(nextNumber: 4, missions: [
            sampleMission("M1", .done), sampleMission("M2", .fault), sampleMission("M3", .ended),
        ]))
        defer { rig.agent.drain() }
        rig.launch("A")
        rig.launch("B")
        check(rig.control.headerLabel == "2 RUNNING · 3 FINISHED", "header \(rig.control.headerLabel)")
    }
}

func testShutdownDeniesAndCancels() {
    onMain {
        let rig = MissionRig()
        rig.launch()
        rig.agent.emit("M1", .asked(bash("r1")))
        rig.control.shutdown()
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: false)] && rig.agent.cancelledAll, "shutdown")
        check((rig.control.questions["M1"] ?? []).isEmpty, "question left open")
        rig.settle()
        // Still live in the file, so the next launch shows it interrupted and it can resume.
        check(rig.store.load().missions.first?.status.isLive == true, "saved \(String(describing: rig.store.load().missions.first?.status))")
    }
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

func testStartPicksLeader() {
    onMain {
        let rig = MissionRig(); defer { rig.agent.drain() }
        rig.launch("Acme FR"); rig.launch("Globex")
        check(rig.mission("M1")?.leader == TeamLeader(name: LeaderPicker.fallbackNames[0], voice: nil),
              "M1 \(String(describing: rig.mission("M1")?.leader))")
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

private func write(_ id: String, _ path: String) -> PermissionRequest {
    PermissionRequest(requestID: id, toolName: "Write", toolUseID: "t-\(id)", detail: path,
                      input: .object(["file_path": .string(path)]))
}

func testMissionAutoApprovesSavedRule() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.control.allowExtra = ["Bash(ls)"]
        rig.agent.emit("M1", .asked(bash("r1")))
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: true)], "answers \(rig.agent.answers)")
        check(rig.status("M1") == .running && (rig.control.questions["M1"] ?? []).isEmpty, "it waited")
    }
}

func testMissionApproveAlwaysNilWhenWithdrawn() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.agent.emit("M1", .asked(bash("r1")))
        rig.agent.emit("M1", .withdrawn(requestID: "r1"))
        check(rig.control.approveAlways(id: "M1") == nil, "a withdrawn question was approved")
        check(rig.agent.answers.isEmpty, "answered \(rig.agent.answers)")
    }
}

/// ALWAYS ALLOW on one question also answers the others a saved rule now covers.
func testMissionApproveClearsMatchingQuestion() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        let path = "/tmp/rr-approve-all.md"
        guard let resolved = MissionPaths.resolved(path) else { return check(false, "couldn't resolve \(path)") }
        rig.agent.emit("M1", .asked(write("r1", path)))
        rig.agent.emit("M1", .asked(write("r2", path)))
        check(rig.control.questions["M1"]?.count == 2, "not both waiting")
        check(rig.control.approveAlways(id: "M1")?.requestID == "r1", "first not approved")
        rig.control.approveSavedRules(["Write(\(resolved))"])
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: true), .init(id: "M1", request: "r2", allow: true)],
              "answers \(rig.agent.answers)")
        check((rig.control.questions["M1"] ?? []).isEmpty && rig.status("M1") == .running, "second question left open")
    }
}

func testMissionAlwaysAllowHandsTheRequestOn() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        var saved: PermissionRequest?
        rig.control.onAlwaysAllow = { saved = $0 }
        rig.agent.emit("M1", .asked(bash("r1")))
        rig.control.alwaysAllow(id: "M1")
        check(saved?.requestID == "r1", "not handed on: \(String(describing: saved))")
        check(rig.agent.answers == [.init(id: "M1", request: "r1", allow: true)], "answers \(rig.agent.answers)")
    }
}
