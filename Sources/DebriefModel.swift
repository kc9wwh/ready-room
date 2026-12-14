import Combine
import Foundation

@MainActor
final class LeaderSpeech: CommsSpeech {
    private let base: MLXAudio
    private let profile: VoiceProfile?

    init(base: MLXAudio, profile: VoiceProfile?) {
        self.base = base
        self.profile = profile
    }

    func transcribe(_ wav: Data) async throws -> String {
        try await base.transcribe(wav)
    }

    func speak(_ text: String) async throws -> Data {
        if let profile { return try await base.speak(text, voice: profile) }
        return try await base.speak(text)
    }
}

enum DebriefState: Equatable {
    case standby
    case listening
    case transcribing
    case working
    case speaking
    case error(String)

    var label: String {
        switch self {
        case .standby: return "STANDBY"
        case .listening: return "LISTENING"
        case .transcribing: return "TRANSCRIBING"
        case .working: return "WORKING"
        case .speaking: return "SPEAKING"
        case .error: return "FAULT"
        }
    }

    var isLive: Bool {
        switch self {
        case .listening, .transcribing, .working, .speaking: return true
        case .standby, .error: return false
        }
    }
}

@MainActor
final class DebriefModel: ObservableObject {
    static let nothingNote = "NOTHING TO DEBRIEF YET"

    @Published private(set) var openID: String?
    /// Last card clicked for debrief, used to highlight its pill on overflow flash.
    @Published var lastRequestedID: String? = nil
    /// Last opened card id, kept across `close()` so the LCARS clip-out animation still draws the content.
    private(set) var displayedID: String?
    @Published private(set) var state = DebriefState.standby
    @Published private(set) var level: Float = 0
    @Published private(set) var liveReply = ""
    @Published private(set) var note: String?

    var onTurnStarts: (() -> Void)?
    var onAudioFocus: ((Bool) -> Void)?

    private let missions: MissionControl
    private let speech: CommsSpeech
    private let voiceFor: (TeamLeader?) -> CommsSpeech
    private let recorder: CommsRecorder
    private let player: CommsPlayer
    private let otherVoiceBusy: () -> Bool
    private let now: () -> Date

    private var hold = HoldToTalk()
    private var turnID = 0
    private var turnTask: Task<Void, Never>?
    private var revealWork: DispatchWorkItem?
    private var hasFocus = false
    private var talkingID: String?
    private var talkingTurnID: Int?
    private var talkSilenced = false
    private var replyAfterTool = ""
    private var fence = FenceGate()
    private var sentences = SentenceStream()
    private var voice: CommsVoice?
    private var missionsWatch: AnyCancellable?

    init(missions: MissionControl, speech: CommsSpeech, voiceFor: @escaping (TeamLeader?) -> CommsSpeech,
         recorder: CommsRecorder, player: CommsPlayer, otherVoiceBusy: @escaping () -> Bool,
         now: @escaping () -> Date = Date.init) {
        self.missions = missions
        self.speech = speech
        self.voiceFor = voiceFor
        self.recorder = recorder
        self.player = player
        self.otherVoiceBusy = otherVoiceBusy
        self.now = now

        missions.onTalkProgress = { [weak self] id, event in self?.talkProgress(id, event) }
        missions.onTalkEnded = { [weak self] id, end in self?.talkEnded(id, end) }
        // @Published fires before the value is stored: inspect the array handed over.
        missionsWatch = missions.$missions.sink { [weak self] list in
            self?.missionsChanged(list)
        }
    }

    // MARK: Display & input

    func open(id: String) {
        guard let m = missions.missions.first(where: { $0.id == id }) else { return }
        guard !m.status.isLive || missions.talking[id] != nil else { return }
        lastRequestedID = id
        if openID != id {
            if let prev = openID {
                _ = missions.stopTalk(id: prev)
            }
            stopLocalTurn()
            hold = HoldToTalk()
            setFocus(false)
        }
        openID = id
        displayedID = id
        missions.acknowledge(id: id)
        missions.watch(id)
        note = m.sessionID == nil ? Self.nothingNote : nil
        if missions.talking[id] == .changing {
            state = .working
        } else if talkingID != id {
            state = .standby
        }
    }

    func close() {
        guard let id = openID else { return }
        _ = missions.stopTalk(id: id)
        stopLocalTurn()
        hold = HoldToTalk()
        openID = nil
        note = nil
        state = .standby
        missions.watch(nil)
        setFocus(false)
    }

    /// Clears the rendered mission once the debrief window finishes closing (unless reopened first).
    func didHide() {
        if openID == nil { displayedID = nil }
    }

    var canTalk: Bool {
        guard let id = openID, let m = missions.missions.first(where: { $0.id == id }), m.sessionID != nil else {
            return false
        }
        if let phase = missions.talking[id] { return phase == .answering }
        return !m.status.isLive
    }

    func toggle() {
        if state == .listening {
            finishListening()
        } else if canTalk {
            if state.isLive || talkingID != nil { cutIn() }
            beginListening(revealAfter: 0)
        }
    }

    func hotkeyPressed() {
        guard openID != nil, state != .listening, canTalk, hold.press(at: now()) != nil else { return }
        if state.isLive || talkingID != nil { cutIn() }
        beginListening(revealAfter: HoldToTalk.minimumHold)
    }

    func hotkeyReleased() {
        switch hold.release(at: now()) {
        case .finish?: finishListening()
        case .cancel?: cancelListening()
        default: break
        }
    }

    func yield() {
        hold = HoldToTalk()
        if let id = talkingID { _ = missions.stopTalk(id: id) }
        stopLocalTurn()
        if let id = openID, missions.talking[id] == .changing {
            state = .working
        } else {
            state = .standby
        }
        setFocus(false)
    }

    /// For offline renders (`tools/comms`) only.
    func stage(openID: String?, state: DebriefState, liveReply: String = "", note: String? = nil) {
        self.openID = openID
        self.displayedID = openID
        self.state = state
        self.liveReply = liveReply
        self.note = note
    }

    // MARK: Listening

    private func cutIn() {
        if let id = talkingID { _ = missions.stopTalk(id: id) }
        stopLocalTurn()
        state = .standby
    }

    private func stopLocalTurn() {
        turnID += 1
        turnTask?.cancel()
        turnTask = nil
        revealWork?.cancel()
        revealWork = nil
        if state == .listening { recorder.cancel() }
        voice?.stop()
        voice = nil
        player.stop()
        talkingID = nil
        talkingTurnID = nil
        talkSilenced = false
        replyAfterTool = ""
        liveReply = ""
        level = 0
    }

    private func beginListening(revealAfter delay: TimeInterval) {
        guard state != .listening else { return }
        note = nil
        switch recorder.access {
        case .denied:
            return fail("NO MICROPHONE ACCESS")
        case .undetermined:
            let prompt = "ALLOW THE MICROPHONE WHEN MACOS ASKS"
            guard note != prompt else { return }
            note = prompt
            state = .standby
            Task { [weak self] in
                guard let self else { return }
                let granted = await self.recorder.requestAccess()
                guard self.note == prompt, self.state == .standby else { return }
                self.note = granted ? "MICROPHONE ALLOWED · TALK AGAIN" : nil
                if !granted { self.fail("NO MICROPHONE ACCESS") }
            }
            return
        case .granted:
            break
        }
        onTurnStarts?()
        state = .listening
        do {
            try recorder.start(level: { [weak self] v in if self?.state == .listening { self?.level = v } },
                               limit: { [weak self] in self?.finishListening() })
        } catch {
            return fail(Self.problemTitle(error))
        }
        if delay <= 0 {
            setFocus(true)
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state == .listening else { return }
                self.setFocus(true)
            }
            revealWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func cancelListening() {
        guard state == .listening else { return }
        revealWork?.cancel()
        revealWork = nil
        recorder.cancel()
        level = 0
        state = .standby
        setFocus(false)
    }

    private func finishListening() {
        guard state == .listening else { return }
        revealWork?.cancel()
        revealWork = nil
        let wav = recorder.stop()
        level = 0
        guard let wav else {
            note = "TOO SHORT"
            state = .standby
            setFocus(false)
            return
        }
        setFocus(true)
        state = .transcribing
        turnID += 1
        let id = turnID
        let cardID = openID
        turnTask = Task { [weak self] in await self?.runTurn(id, cardID: cardID, wav: wav) }
    }

    // MARK: Talk turn & streaming

    private func isCurrent(_ id: Int) -> Bool { id == turnID && !Task.isCancelled }

    private func runTurn(_ id: Int, cardID: String?, wav: Data) async {
        guard let cardID else { return }
        do {
            let said = try await speech.transcribe(wav).trimmingCharacters(in: .whitespacesAndNewlines)
            guard isCurrent(id) else { return }
            guard !said.isEmpty else { return fail("DIDN'T CATCH THAT") }
            guard let m = missions.missions.first(where: { $0.id == cardID }) else { return }
            let leaderSpeech = voiceFor(m.leader)
            let outcome = missions.talk(id: cardID, text: said)
            guard outcome == .started else {
                return fail(outcome == .busy ? "TEAM IS BUSY" : Self.nothingNote)
            }
            talkingID = cardID
            talkingTurnID = id
            talkSilenced = false
            replyAfterTool = ""
            fence = FenceGate()
            sentences = SentenceStream()
            liveReply = ""
            state = .working
            startVoice(id, speech: leaderSpeech)
        } catch {
            guard isCurrent(id) else { return }
            fail(Self.problemTitle(error))
        }
    }

    private func startVoice(_ id: Int, speech: CommsSpeech) {
        let v = CommsVoice(speech: speech, player: player)
        v.onPlaying = { [weak self] on in self?.voicePlaying(on, turn: id) }
        voice = v
    }

    private func talkProgress(_ cardID: String, _ event: TurnProgress) {
        guard cardID == talkingID, let id = talkingTurnID, id == turnID else { return }
        switch event {
        case .text(let piece):
            let visible = fence.append(piece)
            guard !visible.isEmpty else { return }
            liveReply += visible
            if talkSilenced {
                replyAfterTool += visible
            } else {
                say(sentences.append(visible))
            }
        case .tools:
            replyAfterTool = ""
            guard !talkSilenced else { return }
            talkSilenced = true
            let tail = fence.flush()
            if !tail.isEmpty {
                liveReply += tail
                say(sentences.append(tail))
            }
            say(sentences.flush())
            if voice?.isBusy != true { state = .working }
        case .textDone:
            guard !talkSilenced else { return }
            let tail = fence.flush()
            if !tail.isEmpty {
                liveReply += tail
                say(sentences.append(tail))
            }
            say(sentences.flush())
        case .session:
            break
        }
    }

    private func talkEnded(_ cardID: String, _ end: TalkEnd) {
        if cardID == talkingID, let id = talkingTurnID {
            let wasSilenced = talkSilenced
            let postToolTail = fence.flush()
            let postTool = (replyAfterTool + postToolTail).trimmingCharacters(in: .whitespacesAndNewlines)
            let currentVoice = voice
            let streamedBeforeEnd = liveReply
            talkingID = nil
            talkingTurnID = nil
            talkSilenced = false
            replyAfterTool = ""
            liveReply = ""

            switch end {
            case .stopped:
                currentVoice?.stop()
                if voice === currentVoice { voice = nil }
                if state != .listening {
                    state = .standby
                    setFocus(false)
                }
            case .failed(let msg):
                currentVoice?.stop()
                if voice === currentVoice { voice = nil }
                state = .error(msg)
                setFocus(false)
            case .answered:
                if !wasSilenced {
                    if !postToolTail.isEmpty { say(sentences.append(postToolTail)) }
                    say(sentences.flush())
                    if streamedBeforeEnd.isEmpty, postToolTail.isEmpty,
                       let last = missions.missions.first(where: { $0.id == cardID })?.debrief.last,
                       last.speaker == .leader {
                        say(SpeechText.chunks(SpeechText.plain(last.text)))
                    }
                    drainVoice(currentVoice, id: id)
                } else {
                    let answerText: String
                    if !postTool.isEmpty {
                        answerText = postTool
                    } else if streamedBeforeEnd.isEmpty,
                              let last = missions.missions.first(where: { $0.id == cardID })?.debrief.last,
                              last.speaker == .leader {
                        answerText = last.text
                    } else {
                        answerText = ""
                    }
                    turnTask = Task { [weak self] in
                        guard let self else { return }
                        if let v = currentVoice, v.isBusy {
                            await v.drain()
                            guard self.isCurrent(id) else { return }
                        }
                        if self.voice === currentVoice { self.voice = nil }
                        if self.state == .working || self.state == .speaking { self.state = .standby }
                        await self.speakReportIfOpen(cardID: cardID, report: answerText, id: id)
                    }
                }
            case .changed(let report):
                if !wasSilenced {
                    if !postToolTail.isEmpty { say(sentences.append(postToolTail)) }
                    say(sentences.flush())
                    drainVoice(currentVoice, id: id)
                } else {
                    turnTask = Task { [weak self] in
                        guard let self else { return }
                        if let v = currentVoice, v.isBusy {
                            await v.drain()
                            guard self.isCurrent(id) else { return }
                        }
                        if self.voice === currentVoice { self.voice = nil }
                        if self.state == .working || self.state == .speaking { self.state = .standby }
                        await self.speakReportIfOpen(cardID: cardID, report: report, id: id)
                    }
                }
            }
            return
        }

        if cardID == openID && talkingID == nil && (state == .working || state == .speaking) {
            state = .standby
        }
        // A background change finished while the user wasn't currently talking to that card.
        if case .changed(let report) = end, cardID == openID, !report.isEmpty, !state.isLive, !otherVoiceBusy() {
            turnID += 1
            let id = turnID
            Task { [weak self] in
                await self?.speakReportIfOpen(cardID: cardID, report: report, id: id)
            }
        }
    }

    private func drainVoice(_ v: CommsVoice?, id: Int) {
        turnTask = Task { [weak self] in
            guard let self else { return }
            if let v, v.isBusy {
                self.state = .speaking
                await v.drain()
                guard self.isCurrent(id) else { return }
            }
            if let err = v?.error {
                self.fail(Self.problemTitle(err))
                return
            }
            if self.voice === v { self.voice = nil }
            self.state = .standby
            self.setFocus(false)
        }
    }

    private func speakReportIfOpen(cardID: String, report: String, id: Int) async {
        guard cardID == openID, !report.isEmpty, !otherVoiceBusy(), !state.isLive,
              let m = missions.missions.first(where: { $0.id == cardID }) else {
            if cardID == openID, !state.isLive {
                state = .standby
                setFocus(false)
            }
            return
        }
        let chunks = SpeechText.chunks(SpeechText.plain(report))
        guard !chunks.isEmpty else {
            state = .standby
            setFocus(false)
            return
        }
        let reportVoice = CommsVoice(speech: voiceFor(m.leader), player: player)
        reportVoice.onPlaying = { [weak self] on in self?.voicePlaying(on, turn: id) }
        voice = reportVoice
        setFocus(true)
        chunks.forEach { reportVoice.say($0) }
        if reportVoice.isBusy {
            state = .speaking
            await reportVoice.drain()
            guard isCurrent(id) else { return }
        }
        if let err = reportVoice.error {
            fail(Self.problemTitle(err))
            return
        }
        if voice === reportVoice { voice = nil }
        state = .standby
        setFocus(false)
    }

    private func say(_ chunks: [String]) {
        guard let voice else { return }
        chunks.forEach { voice.say($0) }
    }

    private func voicePlaying(_ on: Bool, turn id: Int) {
        guard id == turnID else { return }
        if on, state == .working { state = .speaking }
        if !on, state == .speaking, talkingID != nil || openIsChanging { state = .working }
    }

    private var openIsChanging: Bool {
        guard let id = openID else { return false }
        return missions.talking[id] == .changing
    }

    private func missionsChanged(_ list: [AwayMission]) {
        guard let id = openID, !list.contains(where: { $0.id == id }) else { return }
        stopLocalTurn()
        hold = HoldToTalk()
        openID = nil
        displayedID = nil
        note = nil
        state = .standby
        missions.watch(nil)
        setFocus(false)
    }

    private func fail(_ title: String) {
        turnID += 1
        turnTask?.cancel()
        turnTask = nil
        voice?.stop()
        voice = nil
        player.stop()
        talkingID = nil
        talkingTurnID = nil
        talkSilenced = false
        replyAfterTool = ""
        liveReply = ""
        level = 0
        state = .error(title)
        setFocus(false)
    }

    private func setFocus(_ on: Bool) {
        guard on != hasFocus else { return }
        hasFocus = on
        onAudioFocus?(on)
    }

    private static func problemTitle(_ error: Error) -> String {
        CommsModel.problem(for: error, config: DaxConfig()).title
    }
}
