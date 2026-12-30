import Foundation

let commsModelTests: [(String, () throws -> Void)] = [
    ("testMissionDoneAndCounts", testMissionDoneAndCounts),
    ("testMissionWaitsThenFinishes", testMissionWaitsThenFinishes),
    ("testMissionDeniedAndFault", testMissionDeniedAndFault),
    ("testMissionEndedOrDoneOnClose", testMissionEndedOrDoneOnClose),
    ("testNoMissionBeforeTranscript", testNoMissionBeforeTranscript),
    ("testMissionTitleIsOneLine", testMissionTitleIsOneLine),
    ("testTurnSpeaksReplyAndSavesSession", testTurnSpeaksReplyAndSavesSession),
    ("testEmptyTranscriptSkipsClaude", testEmptyTranscriptSkipsClaude),
    ("testStaleSessionRetriesFresh", testStaleSessionRetriesFresh),
    ("testDenialsNeedApproval", testDenialsNeedApproval),
    ("testOfflineAndClaudeErrors", testOfflineAndClaudeErrors),
    ("testCloseCancelsTurn", testCloseCancelsTurn),
    ("testHotkeyTapStartsNothing", testHotkeyTapStartsNothing),
    ("testMicAccessFirstRun", testMicAccessFirstRun),
    ("testAutoCloseUnlessPinned", testAutoCloseUnlessPinned),
    ("testPanelModeNeverAutoCloses", testPanelModeNeverAutoCloses),
    ("testPanelToggleHidesAndTurnCarriesOn", testPanelToggleHidesAndTurnCarriesOn),
    ("testEndTurnKeepsSurfaceOut", testEndTurnKeepsSurfaceOut),
    ("testMutedReplyIsNotSpoken", testMutedReplyIsNotSpoken),
    ("testMutedTurnLeavesMediaAlone", testMutedTurnLeavesMediaAlone),
    ("testMuteMidTurnLiftsTheDuck", testMuteMidTurnLiftsTheDuck),
    ("testMuteWhileListeningLiftsTheDuck", testMuteWhileListeningLiftsTheDuck),
    ("testMutedSendTextNeverDucks", testMutedSendTextNeverDucks),
    ("testNewConversationInPanelModeStaysOpen", testNewConversationInPanelModeStaysOpen),
    ("testSwitchingDisplayMidApprovalKeepsQuestion", testSwitchingDisplayMidApprovalKeepsQuestion),
    ("testSwitchDisplayAsksTheApp", testSwitchDisplayAsksTheApp),
    ("testTogglePanelShowsHistory", testTogglePanelShowsHistory),
    ("testApprovalAllowedMidTurn", testApprovalAllowedMidTurn),
    ("testPanelDenialIsNotNeedsApproval", testPanelDenialIsNotNeedsApproval),
    ("testApprovalsQueueInOrder", testApprovalsQueueInOrder),
    ("testCloseWhileAwaitingDenies", testCloseWhileAwaitingDenies),
    ("testWithdrawnRequestMovesOn", testWithdrawnRequestMovesOn),
    ("testHotkeyTapKeepsClickRecording", testHotkeyTapKeepsClickRecording),
    ("testOtherZeroTurnErrorKeepsSession", testOtherZeroTurnErrorKeepsSession),
    ("testFloatsAboveAppsWhileLive", testFloatsAboveAppsWhileLive),
    ("testMuteResetsInTheFlyout", testMuteResetsInTheFlyout),
    ("testCanEndWhileListeningOrBusy", testCanEndWhileListeningOrBusy),
    ("testBriefingLeadsTheMessage", testBriefingLeadsTheMessage),
    ("testDockedPanelComesBack", testDockedPanelComesBack),
    ("testPutAwayPanelStaysAway", testPutAwayPanelStaysAway),
    ("testFlyoutDoesntReopen", testFlyoutDoesntReopen),
    ("testCommsTurnStartsAndYield", testCommsTurnStartsAndYield),
    ("testSendTextSkipsMicAndUsesBriefing", testSendTextSkipsMicAndUsesBriefing),
    ("testSendTextCutsInAndRejectsBlank", testSendTextCutsInAndRejectsBlank),
    ("testCommsAutoApprovesSavedRule", testCommsAutoApprovesSavedRule),
    ("testCommsApproveAlwaysNilWhenWithdrawn", testCommsApproveAlwaysNilWhenWithdrawn),
]

func testCommsTurnStartsAndYield() {
    onMain {
        let rig = CommsRig()
        let starts = Box(0)
        rig.model.onTurnStarts = { starts.value += 1 }
        rig.agent.hang = true
        rig.talk()
        check(spin { !rig.agent.calls.isEmpty }, "didn't start")
        check(starts.value == 1, "onTurnStarts \(starts.value)")
        rig.model.yieldVoice()
        check(rig.agent.cancelled && rig.model.state == .standby, "yieldVoice didn't end turn")
        rig.model.yieldVoice()
        check(rig.model.state == .standby && starts.value == 1, "idle yieldVoice changed state")
    }
}

func testSendTextSkipsMicAndUsesBriefing() {
    onMain {
        let rig = CommsRig()
        let starts = Box(0)
        rig.model.onTurnStarts = { starts.value += 1 }
        rig.model.briefing = { "READY ROOM BRIEFING" }
        rig.agent.turns = [turn("Page answered")]
        rig.model.sendText("  Help with this page  ")
        check(spin { rig.agent.calls.count == 1 }, "text didn't reach Claude")
        check(rig.recorder.started == 0, "browser text opened the microphone")
        check(rig.model.isOpen && rig.model.exchanges.first?.you == "Help with this page", "COMMS shows the typed exchange")
        check(rig.agent.calls.first?.prompt == "READY ROOM BRIEFING\n\nHelp with this page", "normal briefing path \(rig.agent.calls)")
        check(starts.value == 1, "other voices yield for a typed turn")
        check(spin { rig.model.state == .standby }, "typed turn didn't finish")
        check(rig.model.exchanges.first?.dax == "Page answered", "typed answer missing")
    }
}

func testSendTextCutsInAndRejectsBlank() {
    onMain {
        let rig = CommsRig()
        rig.agent.hang = true
        rig.model.sendText("first")
        check(spin { rig.agent.calls.count == 1 }, "first turn didn't start")
        rig.agent.hang = false
        rig.agent.turns = [turn("second answer")]
        rig.model.sendText("second")
        check(spin { rig.agent.calls.count == 2 }, "second turn didn't replace the first")
        check(rig.model.exchanges.last?.you == "second", "old exchange wasn't ended")
        rig.model.sendText("   ")
        check(rig.agent.calls.count == 2, "blank text started a turn")
        check(spin { rig.model.state == .standby }, "second turn didn't finish")
    }
}

// MARK: Fakes

@MainActor final class FakeSpeech: CommsSpeech {
    var transcript = "What's on my calendar today?"
    var transcribeError: Error?
    var speakError: Error?
    var spoken: [String] = []
    func transcribe(_ wav: Data) async throws -> String {
        if let e = transcribeError { throw e }
        return transcript
    }
    func speak(_ text: String, play: @escaping @MainActor (Data) throws -> Void) async throws {
        if let e = speakError { throw e }
        spoken.append(text)
        try play(WAV.encode(pcm16: [0, 0, 0], sampleRate: 24_000))
    }
}

@MainActor final class FakeAgent: CommsAgent {
    var turns: [ClaudeTurn] = []
    var calls: [(prompt: String, resume: String?)] = []
    var cancelled = false
    /// When set, `send` waits until cancelled, like a slow turn.
    var hang = false
    /// When set, `send` waits until `release()` (which returns the next turn) or a cancel.
    var hold = false
    /// Streamed at the start of the next `send`, before any question.
    var streams: [TurnProgress] = []
    /// Asked all at once at the start of the next `send`, which then waits until each is answered or withdrawn.
    var asks: [PermissionRequest] = []
    private(set) var answers: [(id: String, allow: Bool)] = []
    /// The conversation each early start was for.
    private(set) var prepared: [String?] = []
    private(set) var discarded = 0
    private var outstanding: Set<String> = []
    private var emit: ((PermissionEvent) -> Void)?
    private var progress: ((TurnProgress) -> Void)?
    private var waiting: CheckedContinuation<Void, Never>?
    private var released = false

    func send(_ prompt: String, resume: String?, permissions: @escaping @MainActor (PermissionEvent) -> Void,
              progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn {
        calls.append((prompt, resume))
        // Like the runner, cancel() reaches only the turn running now.
        cancelled = false
        released = false
        emit = permissions
        self.progress = progress
        let toStream = streams
        streams = []
        toStream.forEach { progress($0) }
        let toAsk = asks
        asks = []
        outstanding = Set(toAsk.map(\.requestID))
        toAsk.forEach { permissions(.asked($0)) }
        while !outstanding.isEmpty && !cancelled { await withCheckedContinuation { waiting = $0 } }
        if cancelled { throw ClaudeRunError.cancelled }
        if hang {
            await withCheckedContinuation { waiting = $0 }
            throw ClaudeRunError.cancelled
        }
        if hold {
            while !released && !cancelled { await withCheckedContinuation { waiting = $0 } }
            if cancelled { throw ClaudeRunError.cancelled }
        }
        return turns.isEmpty ? turn("Nothing on the books.") : turns.removeFirst()
    }
    /// More of the turn running now, as Claude Code would stream it.
    func stream(_ p: TurnProgress) { progress?(p) }
    /// A held turn ends with the next of `turns`.
    func release() {
        released = true
        wake()
    }
    func answer(_ request: PermissionRequest, allow: Bool) {
        answers.append((request.requestID, allow))
        outstanding.remove(request.requestID)
        wake()
    }
    /// Claude Code took a question back (it was cancelled on its side).
    func withdraw(_ id: String) {
        outstanding.remove(id)
        emit?(.withdrawn(requestID: id))
        wake()
    }
    func prepare(resume: String?) { prepared.append(resume) }
    func discardPrepared() { discarded += 1 }
    func cancel() {
        cancelled = true
        wake()
    }
    private func wake() {
        waiting?.resume()
        waiting = nil
    }
}

func ask(_ id: String, _ tool: String = "Write", _ detail: String? = "/tmp/probe.txt", toolUse: String? = nil) -> PermissionRequest {
    PermissionRequest(requestID: id, toolName: tool, toolUseID: toolUse ?? "toolu-\(id)", detail: detail,
                      input: .object(["file_path": .string(detail ?? "")]))
}

@MainActor final class FakeRecorder: CommsRecorder {
    var access = MicAccess.granted
    var grantOnRequest = true
    var started = 0
    var cancelled = 0
    func requestAccess() async -> Bool {
        access = grantOnRequest ? .granted : .denied
        return grantOnRequest
    }
    func start(level: @escaping (Float) -> Void, limit: @escaping () -> Void) throws {
        started += 1
        level(0.5)
    }
    var tooShort = false
    func stop() -> Data? { tooShort ? nil : WAV.encode(pcm16: [Int16](repeating: 100, count: 16_000), sampleRate: 16_000) }
    func cancel() { cancelled += 1 }
}

@MainActor final class FakePlayer: CommsPlayer {
    var enqueued = 0
    var stopped = 0
    func enqueue(_ wav: Data) throws { enqueued += 1 }
    /// Keeps a turn in `.speaking` until `stop()`.
    var holdFinish = false
    private var held: (() -> Void)?
    func finish(_ done: @escaping () -> Void) {
        if holdFinish { held = done } else { done() }
    }
    func stop() {
        stopped += 1
        let done = held
        held = nil
        done?()
    }
    /// Everything queued has played (with `holdFinish`).
    func playOut() {
        let done = held
        held = nil
        done?()
    }
}

func turn(_ text: String, session: String = "s-1", isError: Bool = false, turns: Int = 1,
          denials: [PermissionDenial] = [], errors: [String] = []) -> ClaudeTurn {
    ClaudeTurn(sessionID: session,
               result: ClaudeResult(text: text, isError: isError, subtype: isError ? "error_during_execution" : "success",
                                    turns: turns, durationMS: 1200, denials: denials, sessionID: session, errors: errors),
               streamedText: text, stderr: "")
}

@MainActor
struct CommsRig {
    let model: CommsModel
    let speech = FakeSpeech()
    let agent = FakeAgent()
    let recorder = FakeRecorder()
    let player = FakePlayer()
    let sessions = tempSessionStore()
    var focus: [Bool] { focusLog.value }
    private let focusLog = Box<[Bool]>([])
    let clock = Box(at(2026, 12, 4, 14, 22))

    init(autoClose: Double = 0, display: DaxDisplay = .flyout, panelMemory: PanelMemory = tempPanelMemory()) {
        var cfg = DaxConfig(json: ["enabled": true, "workdir": "/Users/you/repos/dax"])
        cfg.autoCloseSeconds = autoClose
        cfg.display = display
        let clock = self.clock
        model = CommsModel(config: cfg, speech: speech, agent: agent, recorder: recorder, player: player,
                           sessions: sessions, panelMemory: panelMemory, now: { clock.value })
        let log = focusLog
        model.onAudioFocus = { log.value.append($0) }
    }

    /// Clicks COMMS twice: listen, then send.
    func talk() {
        model.toggle()
        model.toggle()
    }
}

/// Its own defaults suite, so a test never reads or writes Ready Room's.
func tempPanelMemory() -> PanelMemory {
    PanelMemory(defaults: UserDefaults(suiteName: "rr-panel-tests-\(UUID().uuidString)")!)
}

final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ v: T) { value = v }
}

/// Runs the main run loop until `cond` holds, so the model's main-actor tasks get to run.
@MainActor @discardableResult
func spin(_ timeout: TimeInterval = 2, until cond: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return cond()
}

// MARK: Tests

func testTurnSpeaksReplyAndSavesSession() {
    onMain {
        let rig = CommsRig()
        rig.agent.turns = [turn("You have three meetings, the first at nine.", session: "c4703acd")]
        rig.model.toggle()
        check(rig.model.state == .listening && rig.model.isOpen, "first click: \(rig.model.state), open \(rig.model.isOpen)")
        check(rig.recorder.started == 1 && rig.model.level == 0.5, "mic not started")
        rig.model.toggle()
        check(spin { rig.model.state == .standby && !rig.speech.spoken.isEmpty }, "turn didn't finish: \(rig.model.state)")
        check(rig.agent.calls.map(\.prompt) == ["What's on my calendar today?"] && rig.agent.calls[0].resume == nil, "claude calls \(rig.agent.calls)")
        check(rig.model.exchanges.map(\.you) == ["What's on my calendar today?"], "your line \(rig.model.exchanges)")
        check(rig.model.exchanges.first?.dax == "You have three meetings, the first at nine.", "her line \(rig.model.exchanges)")
        check(rig.speech.spoken == ["You have three meetings, the first at nine."], "spoken \(rig.speech.spoken)")
        check(rig.player.enqueued == 1, "played \(rig.player.enqueued)")
        check(rig.sessions.load()?.id == "c4703acd" && rig.sessions.load()?.workdir == "/Users/you/repos/dax", "session \(String(describing: rig.sessions.load()))")
        check(rig.focus == [true, false], "Spotify pause/resume \(rig.focus)")
        check(rig.model.level == 0, "level left up")

        // The next turn resumes the conversation.
        rig.talk()
        check(spin { rig.agent.calls.count == 2 && rig.model.state == .standby }, "second turn: \(rig.model.state)")
        check(rig.agent.calls[1].resume == "c4703acd", "not resumed: \(rig.agent.calls)")
    }
}

func testEmptyTranscriptSkipsClaude() {
    onMain {
        let rig = CommsRig()
        rig.speech.transcript = "   "
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "no error: \(rig.model.state)")
        check(rig.model.state == .error(CommsProblem(title: "DIDN'T CATCH THAT", fix: nil)), "state \(rig.model.state)")
        check(rig.agent.calls.isEmpty, "Claude called with nothing to say")
        check(rig.model.exchanges.isEmpty, "empty line added")
    }
}

func testStaleSessionRetriesFresh() throws {
    try onMain {
        let rig = CommsRig()
        try rig.sessions.save(DaxSession(id: "old", started: at(2026, 12, 4, 9), workdir: "/Users/you/repos/dax"))
        rig.agent.turns = [turn("", session: "old", isError: true, turns: 0, errors: ["No conversation found with session ID: old"]),
                           turn("Fresh start.", session: "new")]
        rig.talk()
        check(spin { rig.model.state == .standby && rig.agent.calls.count == 2 }, "no retry: \(rig.model.state) \(rig.agent.calls)")
        check(rig.agent.calls.map(\.resume) == ["old", nil], "resume sequence \(rig.agent.calls.map(\.resume))")
        check(rig.sessions.load()?.id == "new", "new session not saved")
        check(rig.speech.spoken == ["Fresh start."], "spoken \(rig.speech.spoken)")
    }
}

func testDenialsNeedApproval() {
    onMain {
        let rig = CommsRig()
        let denial = PermissionDenial(toolName: "mcp__5fcb4fbd-7fec-4c08-a148-ee709caf9134__slack_send_message", toolUseID: "t", detail: nil)
        rig.agent.turns = [turn("I need your OK to post that in Slack.", denials: [denial])]
        rig.talk()
        check(spin { if case .needsApproval = rig.model.state { return true }; return false }, "state \(rig.model.state)")
        check(rig.model.state == .needsApproval([denial]), "denials \(rig.model.state)")
        check(rig.speech.spoken == ["I need your OK to post that in Slack."], "reply not spoken")
        check(rig.model.isOpen, "approval panel closed")
    }
}

func testOfflineAndClaudeErrors() {
    onMain {
        let rig = CommsRig()
        rig.speech.transcribeError = MLXAudioError.offline
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "no error: \(rig.model.state)")
        guard case .error(let p) = rig.model.state else { return }
        check(p.title == "MLX-AUDIO OFFLINE" && p.fix?.contains("voicemode service start mlx-audio") == true, "offline \(p)")
        check(rig.focus.last == false, "Spotify left paused after an error")

        rig.speech.transcribeError = nil
        rig.agent.turns = [turn("Credit balance too low", isError: true, turns: 1)]
        rig.talk()
        check(spin { if case .error(let p) = rig.model.state { return p.title == "CLAUDE ERROR" }; return false }, "claude error: \(rig.model.state)")
        if case .error(let p) = rig.model.state { check(p.fix == "Credit balance too low", "fix \(p)") }

        rig.agent.turns = []
        rig.speech.speakError = MLXAudioError.offline
        rig.talk()
        check(spin { if case .error(let p) = rig.model.state { return p.title == "MLX-AUDIO OFFLINE" }; return false }, "voice error: \(rig.model.state)")
        check(rig.model.exchanges.last?.dax == "Nothing on the books.", "reply text lost when the voice failed")
    }
}

func testCloseCancelsTurn() {
    onMain {
        let rig = CommsRig()
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "not working: \(rig.model.state)")
        check(rig.model.workingSince != nil, "no working clock")
        rig.model.close()
        check(rig.agent.cancelled && rig.player.stopped > 0, "turn not cancelled")
        check(rig.model.state == .standby && !rig.model.isOpen, "after close: \(rig.model.state) open \(rig.model.isOpen)")
        spin(0.1) { false }
        check(rig.model.state == .standby, "cancelled turn came back: \(rig.model.state)")
        check(rig.speech.spoken.isEmpty, "spoke after close")
    }
}

func testHotkeyTapStartsNothing() {
    onMain {
        let rig = CommsRig()
        rig.model.hotkeyPressed()
        check(rig.recorder.started == 1 && rig.model.state == .listening, "mic must start on press, not after the hold")
        check(!rig.model.isOpen, "panel shown before the hold counted")
        rig.clock.value = rig.clock.value.addingTimeInterval(0.1)
        rig.model.hotkeyReleased()
        check(rig.recorder.cancelled == 1 && rig.model.state == .standby, "tap: \(rig.model.state)")
        spin(0.45) { false }
        check(!rig.model.isOpen && rig.agent.calls.isEmpty && rig.focus.isEmpty, "a tap showed the panel or started a turn")

        // A real hold: the panel shows after 300 ms, and release sends.
        rig.model.hotkeyPressed()
        check(spin { rig.model.isOpen }, "panel didn't show during the hold")
        check(rig.focus == [true], "Spotify not paused during the hold")
        rig.clock.value = rig.clock.value.addingTimeInterval(2)
        rig.model.hotkeyReleased()
        check(spin { rig.model.state == .standby && rig.agent.calls.count == 1 }, "hold didn't send: \(rig.model.state)")

        // Busy: a press while she's working cuts her off and listens (CommsStreamingTests has the rest).
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "not working")
        let started = rig.recorder.started
        rig.model.hotkeyPressed()
        check(rig.recorder.started == started + 1 && rig.model.state == .listening, "press while busy didn't cut in: \(rig.model.state)")
        rig.model.close()
    }
}

func testMicAccessFirstRun() {
    onMain {
        let rig = CommsRig()
        rig.recorder.access = .undetermined
        rig.model.toggle()
        check(rig.recorder.started == 0, "mic started before access was granted")
        check(spin { rig.model.notice == "MICROPHONE ALLOWED · TALK AGAIN" }, "notice \(String(describing: rig.model.notice))")
        rig.model.toggle()
        check(rig.model.state == .listening, "second try not listening: \(rig.model.state)")
        rig.model.close()

        rig.recorder.access = .denied
        rig.model.toggle()
        guard case .error(let p) = rig.model.state else { return check(false, "denied mic: \(rig.model.state)") }
        check(p.title == "NO MICROPHONE ACCESS" && p.fix?.contains("Microphone") == true, "denied \(p)")
    }
}

func testAutoCloseUnlessPinned() {
    onMain {
        let rig = CommsRig(autoClose: 0.05)
        rig.talk()
        check(spin { rig.model.state == .standby && !rig.speech.spoken.isEmpty }, "turn: \(rig.model.state)")
        check(spin { !rig.model.isOpen }, "didn't auto-close")

        rig.model.pinned = true
        rig.talk()
        check(spin { rig.speech.spoken.count == 2 && rig.model.state == .standby }, "second turn: \(rig.model.state)")
        spin(0.2) { false }
        check(rig.model.isOpen, "pinned panel closed")
        rig.model.pinned = false
        check(spin { !rig.model.isOpen }, "unpinning didn't start the close timer")
    }
}

func testTogglePanelShowsHistory() {
    onMain {
        let rig = CommsRig()
        rig.model.togglePanel()
        check(rig.model.isOpen, "status click didn't open the panel")
        check(rig.model.state == .standby && rig.recorder.started == 0, "opening the panel started something")
        rig.model.togglePanel()
        check(!rig.model.isOpen, "second click didn't close it")

        // While a turn runs, putting the panel away doesn't cancel it.
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "turn: \(rig.model.state)")
        rig.model.togglePanel()
        check(!rig.model.isOpen && rig.model.state == .working, "hiding cancelled the turn: \(rig.model.state)")

        // Disabled: nothing.
        let off = CommsRig()
        off.model.config.enabled = false
        off.model.togglePanel()
        check(!off.model.isOpen, "opened while disabled")
    }
}

@MainActor func awaiting(_ m: CommsModel) -> PermissionRequest? {
    if case .awaitingApproval(let r) = m.state { return r }
    return nil
}

func testApprovalAllowedMidTurn() {
    onMain {
        let rig = CommsRig(autoClose: 0.05)
        rig.agent.asks = [ask("r1")]
        rig.agent.turns = [turn("Written.")]
        rig.talk()
        check(spin { awaiting(rig.model)?.requestID == "r1" }, "not awaiting: \(rig.model.state)")
        check(rig.model.isOpen && rig.model.state.isBusy, "panel shut or input open while asking")
        spin(0.2) { false }
        check(rig.model.isOpen && awaiting(rig.model) != nil, "auto-closed or moved on while waiting: \(rig.model.state)")
        rig.model.toggle()
        check(awaiting(rig.model) != nil && rig.recorder.started == 1, "TALK while waiting started listening")
        rig.model.approve()
        check(rig.agent.answers.map(\.id) == ["r1"] && rig.agent.answers.first?.allow == true, "answers \(rig.agent.answers)")
        check(spin { rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.speech.spoken == ["Written."], "spoken \(rig.speech.spoken)")
    }
}

func testPanelDenialIsNotNeedsApproval() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1", toolUse: "t1")]
        rig.agent.turns = [turn("Left it alone.", denials: [PermissionDenial(toolName: "Write", toolUseID: "t1", detail: "/tmp/probe.txt")])]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting: \(rig.model.state)")
        rig.model.deny()
        check(rig.agent.answers.first?.allow == false, "answers \(rig.agent.answers)")
        check(spin { rig.model.state == .standby }, "you said no; that's not something to approve: \(rig.model.state)")

        // A denial Claude Code made on its own still shows.
        let other = PermissionDenial(toolName: "Bash", toolUseID: "t2", detail: "rm -rf build")
        rig.agent.asks = [ask("r2", toolUse: "t3")]
        rig.agent.turns = [turn("Half done.", denials: [PermissionDenial(toolName: "Write", toolUseID: "t3", detail: nil), other])]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "second turn not awaiting: \(rig.model.state)")
        rig.model.deny()
        check(spin { rig.model.state == .needsApproval([other]) }, "state \(rig.model.state)")
    }
}

func testApprovalsQueueInOrder() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1"), ask("r2", "Bash", "gh pr list")]
        rig.talk()
        check(spin { awaiting(rig.model)?.requestID == "r1" }, "first: \(rig.model.state)")
        check(rig.model.approvalsWaiting == 2, "waiting \(rig.model.approvalsWaiting)")
        rig.model.approve()
        check(awaiting(rig.model)?.requestID == "r2" && rig.model.approvalsWaiting == 1, "second: \(rig.model.state)")
        rig.model.deny()
        check(spin { rig.model.state == .standby }, "state \(rig.model.state)")
        check(rig.agent.answers.map { "\($0.id):\($0.allow)" } == ["r1:true", "r2:false"], "answers \(rig.agent.answers)")
        check(rig.model.approvalsWaiting == 0, "left waiting")
    }
}

func testCloseWhileAwaitingDenies() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1"), ask("r2")]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting: \(rig.model.state)")
        rig.model.close()
        check(rig.agent.answers.map { "\($0.id):\($0.allow)" } == ["r1:false", "r2:false"], "answers \(rig.agent.answers)")
        check(rig.agent.cancelled && rig.model.state == .standby && !rig.model.isOpen, "turn not ended: \(rig.model.state)")
        check(rig.model.approvalsWaiting == 0, "left waiting")
    }
}

func testWithdrawnRequestMovesOn() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1"), ask("r2")]
        rig.talk()
        check(spin { awaiting(rig.model)?.requestID == "r1" }, "first: \(rig.model.state)")
        rig.agent.withdraw("r1")
        check(awaiting(rig.model)?.requestID == "r2", "didn't move on: \(rig.model.state)")
        rig.agent.withdraw("r2")
        check(spin { rig.model.state == .standby }, "state \(rig.model.state)")
        check(rig.agent.answers.isEmpty, "answered a withdrawn question: \(rig.agent.answers)")
    }
}

/// A rule saved with ALWAYS ALLOW answers a later question itself, before it's shown.
func testCommsAutoApprovesSavedRule() {
    onMain {
        let rig = CommsRig()
        let path = MissionPaths.resolved("/tmp/probe.txt") ?? "/tmp/probe.txt"
        rig.model.config.allowExtra = ["Write(\(path))"]
        rig.agent.asks = [ask("r1")]
        rig.agent.turns = [turn("Written.")]
        rig.talk()
        check(spin { rig.model.state == .standby }, "turn \(rig.model.state)")
        check(rig.agent.answers.map { "\($0.id):\($0.allow)" } == ["r1:true"], "answers \(rig.agent.answers)")
        check(rig.model.approvalsWaiting == 0, "it was shown: \(rig.model.approvalsWaiting)")
    }
}

func testCommsApproveAlwaysNilWhenWithdrawn() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1")]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting: \(rig.model.state)")
        rig.agent.withdraw("r1")
        check(rig.model.approveAlways() == nil, "a withdrawn question was approved")
        check(rig.agent.answers.isEmpty, "answered \(rig.agent.answers)")
    }
}

func testHotkeyTapKeepsClickRecording() {
    onMain {
        let rig = CommsRig()
        rig.model.toggle()
        check(rig.model.state == .listening, "click didn't listen")
        rig.model.hotkeyPressed()
        rig.clock.value = rig.clock.value.addingTimeInterval(0.1)
        rig.model.hotkeyReleased()
        check(rig.model.state == .listening && rig.recorder.cancelled == 0, "a tap cancelled the click's recording: \(rig.model.state)")
        rig.model.toggle()
        check(spin { rig.model.state == .standby && rig.speech.spoken.count == 1 }, "click send: \(rig.model.state)")
    }
}

func testOtherZeroTurnErrorKeepsSession() throws {
    try onMain {
        let rig = CommsRig()
        try rig.sessions.save(DaxSession(id: "old", started: at(2026, 12, 4, 9), workdir: "/Users/you/repos/dax"))
        rig.agent.turns = [turn("", session: "old", isError: true, turns: 0, errors: ["Invalid API key"])]
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "state \(rig.model.state)")
        check(rig.agent.calls.count == 1 && rig.sessions.load()?.id == "old", "dropped the conversation on a transient error")
    }
}

func testMissionDoneAndCounts() {
    onMain {
        let rig = CommsRig()
        rig.talk()
        check(spin { rig.model.state == .standby && !rig.speech.spoken.isEmpty }, "turn \(rig.model.state)")
        check(rig.model.exchanges.last?.status == .done, "status \(String(describing: rig.model.exchanges.last?.status))")
        check(rig.model.exchangeCount == 1 && rig.model.channelOpened == at(2026, 12, 4, 14, 22), "stats")
        rig.model.newConversation()
        check(rig.model.exchangeCount == 0 && rig.model.channelOpened == nil, "stats survived a new conversation")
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

func testMutedTurnLeavesMediaAlone() {
    onMain {
        // A muted Dax says nothing, so her turn must never lower the media — not while you ask, not while
        // she works, not through her silent answer.
        let rig = CommsRig()
        rig.model.muted = true
        rig.agent.hold = true
        rig.agent.turns = [turn("Three meetings today.")]
        rig.talk()
        check(rig.focus.isEmpty, "ducked while listening, muted: \(rig.focus)")
        check(spin { rig.model.state == .working }, "not working: \(rig.model.state)")
        check(rig.focus.isEmpty, "ducked while muted Dax works: \(rig.focus)")
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.focus.isEmpty, "focus \(rig.focus)")
        check(rig.speech.spoken.isEmpty, "spoke while muted")
        check(rig.model.exchanges.last?.dax == "Three meetings today.", "reply lost")
    }
}

func testMuteWhileListeningLiftsTheDuck() {
    onMain {
        // Muting mid-question lifts the duck at once, and the rest of the muted turn stays up.
        let rig = CommsRig()
        rig.agent.hold = true
        rig.model.toggle()
        check(rig.model.state == .listening && rig.focus == [true], "not ducked while listening: \(rig.focus)")
        rig.model.muted = true
        check(rig.focus == [true, false], "mute while listening didn't lift the duck: \(rig.focus)")
        rig.model.toggle()
        check(spin { rig.model.state == .working }, "turn didn't start: \(rig.model.state)")
        check(rig.focus == [true, false], "duck came back while muted: \(rig.focus)")
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.focus == [true, false], "focus \(rig.focus)")
    }
}

func testMuteMidTurnLiftsTheDuck() {
    onMain {
        let rig = CommsRig()
        rig.agent.hold = true
        rig.talk()
        check(spin { rig.model.state == .working }, "not working: \(rig.model.state)")
        check(rig.focus == [true], "not ducked while she works: \(rig.focus)")
        rig.model.muted = true
        check(rig.focus == [true, false], "mute didn't lift the duck: \(rig.focus)")
        // Unmuted again, her coming answer ducks as before.
        rig.model.muted = false
        check(rig.focus == [true, false, true], "unmute didn't duck her answer: \(rig.focus)")
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.focus == [true, false, true, false], "focus \(rig.focus)")
    }
}

func testMutedSendTextNeverDucks() {
    onMain {
        let rig = CommsRig()
        rig.model.muted = true
        rig.agent.turns = [turn("Three meetings today.")]
        rig.model.sendText("What's my day?")
        check(spin { rig.model.state == .standby && rig.model.exchanges.last?.status == .done }, "turn didn't finish")
        check(rig.focus.isEmpty, "ducked media for a muted typed turn: \(rig.focus)")
        check(rig.model.exchanges.last?.dax == "Three meetings today.", "reply lost")

        // Unmuted, a typed turn ducks as before.
        rig.model.muted = false
        rig.agent.hold = true
        rig.agent.turns = [turn("Three more tomorrow.")]
        rig.model.sendText("And tomorrow?")
        check(spin { rig.model.state == .working }, "second turn didn't start")
        check(rig.focus == [true], "typed turn didn't duck: \(rig.focus)")
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "second turn didn't finish")
        check(rig.focus == [true, false], "focus \(rig.focus)")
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

func testFloatsAboveAppsWhileLive() {
    // The panel never takes the keyboard, so it has to float to be seen over the app you're in.
    let ask = ask("r1")
    check(!CommsModel.floatsAboveApps(isOpen: false, state: .listening, pinned: false), "closed panel floats")
    for state in [CommsState.listening, .transcribing, .working, .speaking, .awaitingApproval(ask),
                  .needsApproval([]), .error(CommsProblem(title: "FAULT", fix: nil))] {
        check(CommsModel.floatsAboveApps(isOpen: true, state: state, pinned: false), "\(state.label) not in front")
        check(CommsModel.floatsAboveApps(isOpen: true, state: state, pinned: true), "pinned \(state.label) not in front")
    }
    // Between her answer and the auto-close, or opened from the status line: in front until it closes.
    check(CommsModel.floatsAboveApps(isOpen: true, state: .standby, pinned: false), "unpinned standby not in front")
    // Pinned and idle, it goes back on the desktop like TASKS, so it doesn't cover your work all day.
    check(!CommsModel.floatsAboveApps(isOpen: true, state: .standby, pinned: true), "pinned idle panel floats")
    onMain {
        let rig = CommsRig()
        rig.model.toggle()
        check(rig.model.floatsAboveApps, "listening panel not in front")
    }
}

func testMuteResetsInTheFlyout() {
    onMain {
        // MUTE is only on the side panel: the flyout can't show it or turn it off, so it never carries over.
        let rig = CommsRig(display: .panel)
        rig.model.muted = true
        var cfg = rig.model.config
        cfg.visualizer = .bloom
        rig.model.config = cfg
        check(rig.model.muted, "another setting reset MUTE")
        cfg.display = .flyout
        rig.model.config = cfg
        check(!rig.model.muted, "MUTE carried into the flyout")
        rig.model.muted = true
        cfg.display = .panel
        rig.model.config = cfg
        check(rig.model.muted, "moving to the panel reset MUTE")
    }
}

func testCanEndWhileListeningOrBusy() {
    onMain {
        let rig = CommsRig(display: .panel)
        check(!rig.model.canEnd, "END in standby")
        // END stops the mic too: listening counts.
        rig.model.toggle()
        check(rig.model.state == .listening && rig.model.canEnd, "no END while listening: \(rig.model.state)")
        rig.model.endTurn()
        check(rig.recorder.cancelled == 1 && rig.model.state == .standby && rig.model.isOpen, "END while listening: \(rig.model.state)")
        check(!rig.model.canEnd, "END after the turn ended")
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working } && rig.model.canEnd, "no END while working: \(rig.model.state)")
        rig.model.endTurn()
        rig.agent.hang = false
        rig.agent.turns = [turn("Credit balance too low", isError: true, turns: 1)]
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "state \(rig.model.state)")
        check(!rig.model.canEnd, "END on a fault")
    }
}

func testBriefingLeadsTheMessage() {
    onMain {
        let rig = CommsRig()
        let block = "<ready-room>\nNow: Saturday, December 5, 2026, 9:41 AM CST.\n</ready-room>"
        rig.model.briefing = { block }
        rig.talk()
        check(spin { rig.agent.calls.count == 1 && rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.agent.calls.first?.prompt == block + "\n\nWhat's on my calendar today?", "message \(rig.agent.calls)")
        // The panel shows only what you said.
        check(rig.model.exchanges.map(\.you) == ["What's on my calendar today?"], "your line \(rig.model.exchanges)")

        // Turned off in config.json: just what you said.
        rig.model.config.briefing = false
        rig.talk()
        check(spin { rig.agent.calls.count == 2 && rig.model.state == .standby }, "second turn: \(rig.model.state)")
        check(rig.agent.calls.last?.prompt == "What's on my calendar today?", "message with the briefing off \(rig.agent.calls)")
    }
}

/// Every install relaunches Ready Room: a docked panel that was out comes back out, idle.
func testDockedPanelComesBack() {
    onMain {
        let memory = tempPanelMemory()
        CommsRig(display: .panel, panelMemory: memory).model.togglePanel()
        let relaunched = CommsRig(display: .panel, panelMemory: memory)
        check(!relaunched.model.isOpen, "out before restorePanel")
        relaunched.model.restorePanel()
        check(relaunched.model.isOpen, "docked panel didn't come back after a relaunch")
        check(relaunched.model.state == .standby && relaunched.recorder.started == 0 && relaunched.agent.calls.isEmpty,
              "coming back started something")
        let firstLaunch = CommsRig(display: .panel)
        firstLaunch.model.restorePanel()
        check(!firstLaunch.model.isOpen, "a first launch opened the panel")
    }
}

func testPutAwayPanelStaysAway() {
    onMain {
        let memory = tempPanelMemory()
        let first = CommsRig(display: .panel, panelMemory: memory)
        first.model.togglePanel()
        first.model.togglePanel()
        let byToggle = CommsRig(display: .panel, panelMemory: memory)
        byToggle.model.restorePanel()
        check(!byToggle.model.isOpen, "panel put away with the status line came back")
        byToggle.model.togglePanel()
        byToggle.model.hide()
        let byHide = CommsRig(display: .panel, panelMemory: memory)
        byHide.model.restorePanel()
        check(!byHide.model.isOpen, "panel put away with HIDE came back")
    }
}

/// The flyout is a passing thing: it never comes back by itself.
func testFlyoutDoesntReopen() {
    onMain {
        let memory = tempPanelMemory()
        CommsRig(display: .flyout, panelMemory: memory).model.togglePanel()
        let relaunched = CommsRig(display: .flyout, panelMemory: memory)
        relaunched.model.restorePanel()
        check(!relaunched.model.isOpen, "flyout came back after a relaunch")
    }
}
