import Combine
import Foundation

// COMMS: hold to talk to Dax. One turn is listen → transcribe (mlx-audio) → ask (`claude -p`) → speak
// (mlx-audio, her cloned voice). She speaks each sentence as soon as it has streamed (SentenceStream,
// CommsVoice), and the status line says which tool she's using (ToolStatus). Pressing the hotkey or TALK while
// she's busy cuts her off and listens. The model drives the turn through four small protocols, so the real
// microphone, speech server, CLI and speakers stay in thin adapters and tests can use fakes.

enum MicAccess { case granted, undetermined, denied }

@MainActor protocol CommsSpeech: AnyObject {
    func transcribe(_ wav: Data) async throws -> String
    /// One chunk of her reply: `play` gets each piece of it, as WAV, as soon as it's made. Returns after the last.
    func speak(_ text: String, play: @escaping @MainActor (Data) throws -> Void) async throws
}

@MainActor protocol CommsAgent: AnyObject {
    /// Runs one turn. `permissions` hears, on the main thread, each tool that needs a yes or no; the turn
    /// waits until `answer` gives one. `progress` hears her reply's text and tool calls as they stream, also on
    /// the main thread and before the turn returns.
    func send(_ prompt: String, resume: String?, permissions: @escaping @MainActor (PermissionEvent) -> Void,
              progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn
    func answer(_ request: PermissionRequest, allow: Bool)
    /// You're talking: get ready for a `send` with this `resume`, so it doesn't wait for a start-up.
    func prepare(resume: String?)
    /// Nothing will be sent after all.
    func discardPrepared()
    /// Stops the turn running now, and anything prepared.
    func cancel()
}

@MainActor protocol CommsRecorder: AnyObject {
    var access: MicAccess { get }
    func requestAccess() async -> Bool
    /// Starts the mic. `level` (0–1) arrives about 30 times a second and `limit` once at the length cap,
    /// both on the main thread.
    func start(level: @escaping (Float) -> Void, limit: @escaping () -> Void) throws
    /// Stops the mic and returns the recording as 16 kHz mono WAV, or nil if it was too short to send.
    func stop() -> Data?
    /// Stops the mic and drops the recording.
    func cancel()
}

@MainActor protocol CommsPlayer: AnyObject {
    /// Queues a WAV to play after anything already queued; playback starts with the first.
    func enqueue(_ wav: Data) throws
    /// Calls `done` once everything queued has played, or at once after `stop()`.
    func finish(_ done: @escaping () -> Void)
    func stop()
}

enum CommsRecorderError: Error, Equatable {
    case noInput
    case failed(String)
}

/// What went wrong, in the panel's words, and what fixes it.
struct CommsProblem: Equatable {
    let title: String
    let fix: String?
}

/// One thing you said and her answer.
struct CommsExchange: Identifiable, Equatable {
    let id: Int
    let you: String
    var dax: String?
    var status: MissionStatus = .active
}

enum CommsState: Equatable {
    case standby
    case listening
    case transcribing
    case working
    case speaking
    /// A tool she wants to use is waiting for your yes or no; the turn is paused on it.
    case awaitingApproval(PermissionRequest)
    /// She answered, but tools she needed were denied without asking (the fallback if live prompts fail).
    case needsApproval([PermissionDenial])
    case error(CommsProblem)

    var isBusy: Bool {
        switch self {
        case .transcribing, .working, .speaking, .awaitingApproval: return true
        case .standby, .listening, .needsApproval, .error: return false
        }
    }

    /// A turn is under way, listening included: from the mic opening until she's done or it's ended.
    var isLive: Bool { isBusy || self == .listening }

    var label: String {
        switch self {
        case .standby: return "STANDBY"
        case .listening: return "LISTENING"
        case .transcribing: return "TRANSCRIBING"
        case .working: return "WORKING"
        case .speaking: return "SPEAKING"
        case .awaitingApproval: return "AWAITING APPROVAL"
        case .needsApproval: return "NEEDS APPROVAL"
        case .error: return "FAULT"
        }
    }
}

@MainActor
final class CommsModel: ObservableObject {
    static let historyLimit = 12
    static let offlineNote = "MLX-AUDIO OFFLINE"

    @Published private(set) var state = CommsState.standby
    /// Mic level while listening, 0–1.
    @Published private(set) var level: Float = 0
    @Published private(set) var exchanges: [CommsExchange] = []
    @Published private(set) var workingSince: Date?
    /// The first exchange of this conversation; nil after `newConversation`.
    @Published private(set) var channelOpened: Date?
    /// Every exchange this conversation, not capped by `historyLimit`.
    @Published private(set) var exchangeCount = 0
    /// Whether the COMMS panel should be out. Remembered, so a relaunch puts a docked panel back (`restorePanel`).
    @Published private(set) var isOpen = false {
        didSet { if isOpen != oldValue { panelMemory.wasOpen = isOpen } }
    }
    /// A passing word that isn't a fault, like the first-run microphone prompt.
    @Published private(set) var notice: String?
    /// Something wrong outside a turn, for the COMMS section while it's idle: mlx-audio down at launch, or
    /// the hotkey taken or not understood.
    @Published var standbyNote: String?
    /// The hotkey as the panel shows it ("⌃⌥D"), or nil when there's none.
    @Published var hotkeyHint: String?
    /// How many questions are waiting, the one shown included.
    @Published private(set) var approvalsWaiting = 0
    /// What she's doing while she works, from her latest tool call ("SEARCHING SLACK"); nil once she's
    /// writing her answer, and between turns.
    @Published private(set) var activity: String?
    /// A pinned panel doesn't close by itself.
    @Published var pinned = false {
        didSet { pinned ? cancelAutoClose() : scheduleAutoClose() }
    }

    /// Replies are shown, not spoken. Resets at launch, and on moving to the flyout, which has no MUTE to show it.
    /// Muting while she talks stops her at once; while she's muted, turns never duck the media.
    @Published var muted = false {
        didSet {
            if muted && !oldValue { voice?.hush() }
            syncFocus()
        }
    }
    /// DOCK / POP OUT: the app writes dax.display; the model doesn't write config itself.
    var onSwitchDisplay: ((DaxDisplay) -> Void)?

    /// Switching surface while it's out keeps the turn and the questions; only the auto-close rule changes.
    var config: DaxConfig {
        didSet {
            guard config.display != oldValue.display else { return }
            if config.display == .flyout { muted = false }
            guard isOpen else { return }
            if config.display == .flyout { scheduleAutoClose() } else { cancelAutoClose() }
        }
    }
    var isPanelMode: Bool { config.display == .panel }
    /// True while an unmuted turn is under way — your talk and her answer; ducks and restores active media.
    var onAudioFocus: ((Bool) -> Void)?
    /// Fired when listening begins, so another active voice can yield.
    var onTurnStarts: (() -> Void)?
    /// What the panel shows right now, as a block to start her message with (DaxBriefing).
    var briefing: (() -> String?)?
    /// The COMMS row's mission light was clicked: show the cards. CommsController owns it.
    var onOpenMissions: (() -> Void)?
    /// The side panel was put away (HIDE or Esc), so a mission-only showing of it ends too.
    var onHide: (() -> Void)?

    private let speech: CommsSpeech
    private let agent: CommsAgent
    private let recorder: CommsRecorder
    private let player: CommsPlayer
    private let sessions: DaxSessionStore
    private let panelMemory: PanelMemory
    private let now: () -> Date

    private var hold = HoldToTalk()
    private var turnID = 0
    private var turnTask: Task<Void, Never>?
    private var revealWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var nextExchangeID = 0
    /// The exchange of the turn in flight, once it exists. Read by the ops panel to tie its content to a message.
    private(set) var currentExchange: Int?
    private var hasFocus = false
    /// Questions from this turn, oldest (the one shown) first.
    private var pending: [PermissionRequest] = []
    /// Tool uses you said no to, so the result's denials don't ask you again.
    private var deniedHere: Set<String> = []
    /// The turn in flight: `claude` is running (from working until its result).
    private var agentRunning = false
    /// Its result has arrived, so cutting it short counts as done rather than ended.
    private var answered = false
    /// Her voice for the turn in flight, and her reply as it streams.
    private var voice: CommsVoice?
    private var sentences = SentenceStream()
    private var liveReply = ""
    private static let micPrompt = "ALLOW THE MICROPHONE WHEN MACOS ASKS"

    init(config: DaxConfig, speech: CommsSpeech, agent: CommsAgent, recorder: CommsRecorder, player: CommsPlayer,
         sessions: DaxSessionStore = .standard, panelMemory: PanelMemory = .standard, now: @escaping () -> Date = Date.init) {
        self.config = config
        self.speech = speech
        self.agent = agent
        self.recorder = recorder
        self.player = player
        self.sessions = sessions
        self.panelMemory = panelMemory
        self.now = now
    }

    // MARK: Input

    /// The hotkey went down: the mic starts at once, so the first word isn't lost, but the panel shows only
    /// once the hold has lasted long enough to count.
    /// While she's busy, the press cuts her off first, so a tap just stops her.
    func hotkeyPressed() {
        // Ignored while TALK is already recording, so its release can't end someone else's turn, and while a
        // question waits for APPROVE or DENY.
        guard config.enabled, state != .listening, !isAwaiting, hold.press(at: now()) != nil else { return }
        if state.isBusy { cutIn() }
        beginListening(revealAfter: HoldToTalk.minimumHold)
    }

    func hotkeyReleased() {
        switch hold.release(at: now()) {
        case .finish?: finishListening()
        case .cancel?: cancelListening()
        default: break
        }
    }

    /// The COMMS button and the menu: the first click listens (cutting her off if she's busy), the second sends.
    func toggle() {
        guard config.enabled else { return }
        if state == .listening {
            finishListening()
        } else if canTalk {
            if state.isBusy { cutIn() }
            beginListening(revealAfter: 0)
        }
    }

    /// Whether TALK and the hotkey start listening: always, except while a question waits for APPROVE or DENY.
    var canTalk: Bool { config.enabled && !isAwaiting }

    /// Browser DAX and other typed input: same turn, briefing, session and cancellation path as a spoken question.
    func sendText(_ text: String) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canTalk, !said.isEmpty else { return }
        cancelAutoClose()
        notice = nil
        if state.isBusy || state == .listening { cutIn() }
        onTurnStarts?()
        open()
        turnID += 1
        let id = turnID
        turnTask = Task { [weak self] in await self?.runTurn(id, said) }
    }

    /// The close cap or Esc: ends the turn (mic, Claude, her voice) and puts the surface away.
    func close() {
        endTurn()
        isOpen = false
        notice = nil
        setFocus(false)
    }

    /// Whether END has a turn to stop: from the mic opening until she's done.
    var canEnd: Bool { state.isLive }

    /// END: stops the turn (mic, Claude, her voice; denies what's waiting) and leaves the surface out.
    func endTurn() {
        stopTurn()
        hold = HoldToTalk()
        revealWork?.cancel()
        cancelAutoClose()
        notice = nil
        state = .standby
        setFocus(false)
    }

    /// Another voice is starting: stop Dax's active turn if one is under way.
    func yieldVoice() {
        guard state.isLive else { return }
        endTurn()
    }

    /// Barge-in: the turn ends as END ends it, but the hotkey's hold and Spotify's pause stay, because you're
    /// about to talk.
    private func cutIn() {
        stopTurn()
        state = .standby
    }

    /// Stops the turn in flight, or the mic: what END and a cut-in share.
    private func stopTurn() {
        endCurrentExchange()
        turnID += 1
        turnTask?.cancel()
        turnTask = nil
        denyPending()
        agent.cancel()
        voice?.stop()
        voice = nil
        player.stop()
        if state == .listening { recorder.cancel() }
        agentRunning = false
        activity = nil
        level = 0
        workingSince = nil
    }

    func switchDisplay(to display: DaxDisplay) { onSwitchDisplay?(display) }

    /// The status line in the panel: shows the conversation so far, or puts it away. Putting it away
    /// mid-turn only hides it; the turn carries on.
    func togglePanel() {
        guard config.enabled else { return }
        if isOpen {
            if isPanelMode { hide() } else if state.isBusy || state == .listening { hide() } else { close() }
        } else {
            open()
            if !isPanelMode { scheduleAutoClose() }
        }
    }

    /// Whether the panel floats over other apps' windows. It never takes the keyboard, so without this it
    /// would open behind the app you're in. Pinned and idle, it sits on the desktop like TASKS.
    var floatsAboveApps: Bool { Self.floatsAboveApps(isOpen: isOpen, state: state, pinned: pinned) }

    nonisolated static func floatsAboveApps(isOpen: Bool, state: CommsState, pinned: Bool) -> Bool {
        isOpen && !(pinned && state == .standby)
    }

    /// At launch: a docked panel that was out when Ready Room last ran comes back out, idle. The flyout doesn't.
    func restorePanel() {
        guard config.enabled, isPanelMode, !isOpen, panelMemory.wasOpen else { return }
        open()
    }

    /// Another flyout opened: put the panel away, but let the turn carry on.
    func hide() {
        cancelAutoClose()
        isOpen = false
        onHide?()
    }

    /// NEW MISSION: ends any turn and forgets the conversation; the next turn starts a new one. Away mission cards
    /// aren't touched.
    func newConversation() {
        if isPanelMode { endTurn() } else { close() }
        sessions.clear()
        exchanges = []
        exchangeCount = 0
        channelOpened = nil
    }

    // MARK: Listening

    private func beginListening(revealAfter delay: TimeInterval) {
        guard !state.isBusy, state != .listening else { return }
        cancelAutoClose()
        notice = nil
        switch recorder.access {
        case .denied:
            return fail(CommsProblem(title: "NO MICROPHONE ACCESS",
                                     fix: "System Settings › Privacy & Security › Microphone › Ready Room"))
        case .undetermined:
            guard notice != Self.micPrompt else { return }
            notice = Self.micPrompt
            state = .standby
            open()
            Task { [weak self] in
                guard let self else { return }
                let granted = await self.recorder.requestAccess()
                // Closed, or something else started, while macOS asked.
                guard self.notice == Self.micPrompt, self.state == .standby else { return }
                if granted {
                    self.notice = "MICROPHONE ALLOWED · TALK AGAIN"
                    self.scheduleAutoClose()
                } else {
                    self.notice = nil
                    self.fail(CommsProblem(title: "NO MICROPHONE ACCESS",
                                           fix: "System Settings › Privacy & Security › Microphone › Ready Room"))
                }
            }
            return
        case .granted:
            break
        }
        onTurnStarts?()
        // Listening before the mic starts, so its first level isn't dropped.
        state = .listening
        do {
            try recorder.start(level: { [weak self] v in if self?.state == .listening { self?.level = v } },
                               limit: { [weak self] in self?.finishListening() })
        } catch {
            return fail(Self.problem(for: error, config: config))
        }
        if delay <= 0 {
            reveal()
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state == .listening else { return }
                self.reveal()
            }
            revealWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    /// The hold counts: show the panel, and start `claude` while you talk (a stray tap never gets here).
    private func reveal() {
        open()
        syncFocus()
        agent.prepare(resume: resumable)
    }

    /// The conversation the next turn carries on, if there's one.
    private var resumable: String? {
        sessions.current(now: now(), daily: config.newSessionDaily, workdir: config.workdir)
    }

    /// A stray tap: drop the recording as if nothing happened.
    private func cancelListening() {
        guard state == .listening else { return }
        revealWork?.cancel()
        recorder.cancel()
        agent.discardPrepared()
        level = 0
        state = .standby
        if isOpen { scheduleAutoClose() }
        setFocus(false)
    }

    private func finishListening() {
        guard state == .listening else { return }
        revealWork?.cancel()
        let wav = recorder.stop()
        level = 0
        guard let wav else {
            agent.discardPrepared()
            notice = "TOO SHORT · HOLD TO TALK"
            state = .standby
            setFocus(false)
            return scheduleAutoClose()
        }
        open()
        state = .transcribing
        syncFocus()
        turnID += 1
        let id = turnID
        turnTask = Task { [weak self] in await self?.runTurn(id, wav) }
    }

    // MARK: The turn

    private func isCurrent(_ id: Int) -> Bool { id == turnID && !Task.isCancelled }

    private func runTurn(_ id: Int, _ wav: Data) async {
        do {
            let said = try await speech.transcribe(wav).trimmingCharacters(in: .whitespacesAndNewlines)
            await runTurn(id, said)
        } catch {
            guard isCurrent(id) else { return }
            fail(Self.problem(for: error, config: config))
        }
    }

    private func runTurn(_ id: Int, _ said: String) async {
        do {
            guard isCurrent(id) else { return }
            if standbyNote == Self.offlineNote { standbyNote = nil }
            guard !said.isEmpty else { return fail(CommsProblem(title: "DIDN'T CATCH THAT", fix: nil)) }
            nextExchangeID += 1
            let exchange = nextExchangeID
            exchanges = Array((exchanges + [CommsExchange(id: exchange, you: said)]).suffix(Self.historyLimit))
            currentExchange = exchange
            if exchangeCount == 0 { channelOpened = now() }
            exchangeCount += 1
            state = .working
            workingSince = now()
            syncFocus()
            pending = []
            deniedHere = []
            startVoice(id)

            let turn = try await ask(Self.message(said: said, briefing: config.briefing ? briefing?() : nil), id)
            guard isCurrent(id) else { return }
            agentRunning = false
            workingSince = nil
            pending = []
            approvalsWaiting = 0
            activity = nil
            if let r = turn.result, r.isError {
                return fail(CommsProblem(title: "CLAUDE ERROR", fix: r.text.isEmpty ? r.subtype : r.text))
            }
            // Progress arrives before the result; these only guard against text that never streamed: a tail, or
            // the final answer.
            if !liveReply.isEmpty, turn.streamedText.count > liveReply.count, turn.streamedText.hasPrefix(liveReply) {
                heard(String(turn.streamedText.dropFirst(liveReply.count)))
            }
            if !liveReply.isEmpty, let final = turn.result?.text.trimmingCharacters(in: .whitespacesAndNewlines),
               !final.isEmpty, !liveReply.contains(final) {
                heard("\n\n" + final)
            }
            let streamed = !liveReply.isEmpty
            let reply = (streamed ? liveReply : turn.result?.text ?? turn.streamedText).trimmingCharacters(in: .whitespacesAndNewlines)
            if let i = exchanges.firstIndex(where: { $0.id == exchange }) { exchanges[i].dax = reply }
            answered = true

            // The rest of her reply: its last sentence, or all of it if nothing streamed.
            say(streamed ? sentences.flush() : SpeechText.chunks(SpeechText.plain(reply)))
            if let voice, voice.isBusy {
                state = .speaking
                await voice.drain()
                guard isCurrent(id) else { return }
            }
            if let error = voice?.error { return fail(Self.problem(for: error, config: config)) }
            voice = nil
            let denials = (turn.result?.denials ?? []).filter { !deniedHere.contains($0.toolUseID) }
            setStatus(denials.isEmpty ? .done : .denied)
            currentExchange = nil
            state = denials.isEmpty ? .standby : .needsApproval(denials)
            setFocus(false)
            if denials.isEmpty { scheduleAutoClose() }
        } catch {
            guard isCurrent(id) else { return }
            fail(Self.problem(for: error, config: config))
        }
    }

    // MARK: Her reply as it streams

    private func startVoice(_ id: Int) {
        let voice = CommsVoice(speech: speech, player: player)
        voice.onPlaying = { [weak self] on in self?.voicePlaying(on, turn: id) }
        self.voice = voice
        sentences = SentenceStream()
        liveReply = ""
        answered = false
        activity = nil
        agentRunning = true
    }

    private func progress(_ event: TurnProgress, turn id: Int) {
        guard id == turnID, agentRunning else { return }
        switch event {
        case .text(let piece):
            heard(piece)
        case .tools(let calls):
            activity = ToolStatus.line(calls)
            // What she said before the call is all she'll say until it's done.
            say(sentences.flush())
        case .textDone:
            // The block's last sentence is over; the result is still a second or so away.
            say(sentences.flush())
        case .session:
            // Her session is saved from the turn's result.
            break
        }
    }

    /// A piece of her reply: into the log line, and into her voice once a sentence is complete.
    private func heard(_ piece: String) {
        activity = nil
        liveReply += piece
        if let id = currentExchange, let i = exchanges.firstIndex(where: { $0.id == id }) { exchanges[i].dax = liveReply }
        say(sentences.append(piece))
    }

    private func say(_ chunks: [String]) {
        guard !muted, let voice else { return }
        chunks.forEach { voice.say($0) }
    }

    /// Speaking while her audio plays; back to working when it runs out before `claude` is done.
    private func voicePlaying(_ on: Bool, turn id: Int) {
        guard id == turnID else { return }
        if on, state == .working { state = .speaking }
        if !on, state == .speaking, agentRunning { state = .working }
    }

    /// What goes to Claude: the panel's briefing, when there is one, then what you said.
    nonisolated static func message(said: String, briefing: String?) -> String {
        guard let briefing, !briefing.isEmpty else { return said }
        return briefing + "\n\n" + said
    }

    /// Resumes today's conversation; if Claude Code no longer has it, starts a new one.
    private func ask(_ said: String, _ id: Int) async throws -> ClaudeTurn {
        let cfg = config
        let resume = resumable
        let asked: @MainActor (PermissionEvent) -> Void = { [weak self] event in self?.permission(event, turn: id) }
        let streamed: @MainActor (TurnProgress) -> Void = { [weak self] event in self?.progress(event, turn: id) }
        var turn = try await agent.send(said, resume: resume, permissions: asked, progress: streamed)
        if resume != nil, turn.isStaleResume {
            guard isCurrent(id) else { throw ClaudeRunError.cancelled }
            sessions.clear()
            turn = try await agent.send(said, resume: nil, permissions: asked, progress: streamed)
        }
        if let session = turn.sessionID ?? turn.result?.sessionID, session != resume, turn.result?.isError != true {
            try? sessions.save(DaxSession(id: session, started: now(), workdir: cfg.workdir))
        }
        return turn
    }

    // MARK: Approvals

    /// APPROVE: the tool runs and the turn carries on.
    func approve() { answer(allow: true) }

    /// ALWAYS ALLOW: approve the question shown and hand it back so its rule can be saved. Nil if it was
    /// withdrawn before the click landed.
    @discardableResult
    func approveAlways() -> PermissionRequest? {
        guard case .awaitingApproval(let r) = state, pending.contains(where: { $0.requestID == r.requestID }) else { return nil }
        pending.removeAll { $0.requestID == r.requestID }
        agent.answer(r, allow: true)
        showNextQuestion()
        return r
    }

    /// After a rule is saved: answer every open question it now covers, not just the one clicked.
    func approveSavedRules(_ rules: [String]) {
        let matching = pending.filter { AllowRules.matches($0, rules) }
        guard !matching.isEmpty else { return }
        for r in matching {
            pending.removeAll { $0.requestID == r.requestID }
            NSLog("Ready Room: AUTO-ALLOWED %@ (saved rule)", AllowRules.rule(for: r) ?? r.label)
            agent.answer(r, allow: true)
        }
        showNextQuestion()
    }

    /// DENY: she's told no, and that she shouldn't try another way.
    func deny() { answer(allow: false) }

    private func answer(allow: Bool) {
        guard case .awaitingApproval(let r) = state else { return }
        pending.removeAll { $0.requestID == r.requestID }
        if !allow, let use = r.toolUseID { deniedHere.insert(use) }
        agent.answer(r, allow: allow)
        showNextQuestion()
    }

    private func permission(_ event: PermissionEvent, turn id: Int) {
        switch event {
        case .asked(let r):
            // A question from a turn that's over gets a no.
            guard id == turnID, agentRunning else { return agent.answer(r, allow: false) }
            if AllowRules.matches(r, config.allowExtra) {
                NSLog("Ready Room: AUTO-ALLOWED %@ (saved rule)", AllowRules.rule(for: r) ?? r.label)
                return agent.answer(r, allow: true)
            }
            pending.append(r)
        case .withdrawn(let requestID):
            pending.removeAll { $0.requestID == requestID }
        }
        showNextQuestion()
    }

    private var isAwaiting: Bool {
        if case .awaitingApproval = state { return true }
        return false
    }

    /// The oldest question, or back to working (or speaking) once none are left. The panel stays out while one
    /// waits.
    private func showNextQuestion() {
        approvalsWaiting = pending.count
        guard agentRunning else { return }
        if let next = pending.first {
            if state != .awaitingApproval(next) { state = .awaitingApproval(next) }
            setStatus(.waiting)
            open()
        } else if isAwaiting {
            state = voice?.isPlaying == true ? .speaking : .working
            setStatus(.active)
        }
    }

    private func setStatus(_ status: MissionStatus) {
        guard let id = currentExchange, let i = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[i].status = status
    }

    /// The turn is cut short: it counts as done if her answer had arrived, otherwise ended.
    private func endCurrentExchange() {
        guard currentExchange != nil else { return }
        setStatus(answered ? .done : .ended)
        currentExchange = nil
    }

    private func denyPending() {
        let open = pending
        pending = []
        approvalsWaiting = 0
        open.forEach { agent.answer($0, allow: false) }
    }

    private func fail(_ problem: CommsProblem) {
        if problem.title == Self.offlineNote { standbyNote = Self.offlineNote }
        denyPending()
        agent.discardPrepared()
        voice?.stop()
        voice = nil
        agentRunning = false
        activity = nil
        player.stop()
        setStatus(.fault)
        currentExchange = nil
        workingSince = nil
        level = 0
        state = .error(problem)
        open()
        setFocus(false)
        scheduleAutoClose()
    }

    // MARK: Panel and audio focus

    private func open() {
        cancelAutoClose()
        isOpen = true
    }

    private func scheduleAutoClose() {
        cancelAutoClose()
        guard isOpen, !pinned, !isPanelMode, config.autoCloseSeconds > 0 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.pinned, !self.state.isBusy, self.state != .listening else { return }
            if case .needsApproval = self.state { return }
            self.isOpen = false
            self.notice = nil
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + config.autoCloseSeconds, execute: work)
    }

    private func cancelAutoClose() {
        closeWork?.cancel()
        closeWork = nil
    }

    private func setFocus(_ on: Bool) {
        guard on != hasFocus else { return }
        hasFocus = on
        onAudioFocus?(on)
    }

    /// Whether COMMS wants the media quiet: while an unmuted turn is under way. A muted Dax says nothing —
    /// her turns, from your question to her answer, leave the media alone.
    private var wantsAudioFocus: Bool { state.isLive && !muted }

    /// Brings COMMS's audio focus in line with the turn and MUTE.
    private func syncFocus() {
        setFocus(wantsAudioFocus)
    }

    /// Puts the model in a given state without running a turn; for offline renders (tools/comms) only.
    /// `exchangeCount` defaults to `exchanges.count`.
    func stage(_ state: CommsState, exchanges: [CommsExchange], level: Float = 0, workingSince: Date? = nil,
               notice: String? = nil, open: Bool = true, waiting: Int = 0,
               exchangeCount: Int? = nil, channelOpened: Date? = nil, activity: String? = nil) {
        self.state = state
        self.activity = activity
        approvalsWaiting = waiting
        self.exchanges = exchanges
        self.exchangeCount = exchangeCount ?? exchanges.count
        self.channelOpened = channelOpened
        self.level = level
        self.workingSince = workingSince
        self.notice = notice
        isOpen = open
    }

    // MARK: Problems

    static func problem(for error: Error, config: DaxConfig) -> CommsProblem {
        switch error {
        case let e as MLXAudioError:
            switch e {
            case .offline: return CommsProblem(title: "MLX-AUDIO OFFLINE", fix: "Start it with: voicemode service start mlx-audio")
            case .timedOut: return CommsProblem(title: "MLX-AUDIO NOT ANSWERING", fix: "Try: voicemode service restart mlx-audio")
            case .http(let code): return CommsProblem(title: "MLX-AUDIO ERROR \(code)", fix: "Check the models in dax.sttModel and dax.ttsModel")
            case .badReply: return CommsProblem(title: "MLX-AUDIO SENT AN ODD REPLY", fix: nil)
            case .noVoice(let dir): return CommsProblem(title: "NO VOICE PROFILE", fix: "Needs default.wav and voice.md in \(dir)")
            }
        case let e as ClaudeRunError:
            switch e {
            case .notFound: return CommsProblem(title: "CLAUDE CODE NOT FOUND", fix: "Set dax.claudePath in config.json")
            case .noWorkdir(let dir): return CommsProblem(title: "NO WORKING FOLDER", fix: "dax.workdir: \(dir)")
            case .timedOut(let s): return CommsProblem(title: "NO ANSWER IN \(s) SECONDS", fix: "Raise dax.turnTimeoutSeconds")
            case .launchFailed(let m), .failed(let m): return CommsProblem(title: "CLAUDE CODE FAILED", fix: m)
            case .cancelled: return CommsProblem(title: "CANCELLED", fix: nil)
            }
        case let e as CommsRecorderError:
            switch e {
            case .noInput: return CommsProblem(title: "NO MICROPHONE", fix: "Connect or choose an input in System Settings › Sound")
            case .failed(let m): return CommsProblem(title: "MICROPHONE FAILED", fix: m)
            }
        default:
            return CommsProblem(title: "FAULT", fix: error.localizedDescription)
        }
    }
}
