import Foundation

/// Runs away missions. One `claude -p` run per mission at a time; `id` is the mission's id.
@MainActor protocol MissionAgent: AnyObject {
    /// `permissions` and `progress` hear the run's questions and tool calls on the main thread, before it returns.
    func run(id: String, prompt: String, resume: String?, folder: String, briefFile: String, stardate: String, leader: String?,
             mode: MissionRunMode,
             permissions: @escaping @MainActor (PermissionEvent) -> Void,
             progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn
    func answer(id: String, _ request: PermissionRequest, allow: Bool)
    func cancel(id: String)
    func cancelAll()
}

enum StartOutcome: Equatable {
    case running(String)
    /// `ahead` is how many queued missions start before it.
    case queued(String, ahead: Int)
    /// Its card is FAULT already; `reason` is the card's error.
    case failed(String, reason: String)
}

enum MessageOutcome: Equatable {
    /// It runs now, or as soon as there's room.
    case sent
    /// It's running; the message goes when the current run ends.
    case held
    case unknown
}

enum TalkOutcome: Equatable {
    case started, busy, unavailable
}

enum TalkPhase: Equatable {
    case answering, changing
}

enum TalkEnd: Equatable {
    case answered
    case changed(report: String)
    case failed(String)
    case stopped
}

/// The away missions: their cards, the queue, the runs, their questions, and `missions.json`.
@MainActor final class MissionControl: ObservableObject {
    static let maxRunning = 5
    static let talkingActivity = "TALKING WITH JOSH"

    @Published private(set) var missions: [AwayMission]
    /// What each running mission is doing, from its tool calls ("READING SLACK…").
    @Published private(set) var activity: [String: String] = [:]
    /// Each mission's open questions, oldest first.
    @Published private(set) var questions: [String: [PermissionRequest]] = [:]
    @Published private(set) var talking: [String: TalkPhase] = [:]

    /// The card whose debrief display is currently open.
    private(set) var watching: String?
    var onTalkProgress: ((String, TurnProgress) -> Void)?
    var onTalkEnded: ((String, TalkEnd) -> Void)?
    /// Rules saved by ALWAYS ALLOW; CommsController keeps this in step with `dax.allowExtra`.
    var allowExtra: [String] = []
    /// Called with the question ALWAYS ALLOW approved, so the app can save its rule.
    var onAlwaysAllow: ((PermissionRequest) -> Void)?

    private struct TalkSnapshot {
        let status: AwayStatus
        let error: String?
        let result: MissionResult?
        let finished: Date?
        let seen: Bool
        let reported: Bool
        let checked: [Int]
    }

    private struct Talk {
        let token: UUID
        let snapshot: TalkSnapshot
        var phase: TalkPhase = .answering
        var reply = ""
        var afterLastTool = ""
    }

    private let agent: MissionAgent
    private let store: MissionStore
    private let root: String
    private let voices: [LeaderVoice]
    private let now: () -> Date
    private let exists: (String) -> Bool
    private let random: (Int) -> Int
    private var nextNumber: Int
    /// Missions waiting for room, first in first out, with what each will be told.
    private var queue: [(id: String, prompt: String, resume: String?)] = []
    /// The run each mission has now. A run that ends after it was replaced or cancelled changes nothing.
    private var runs: [String: UUID] = [:]
    private var talks: [String: Talk] = [:]
    /// Brief paths handed to runs this launch, so two missions starting together never share one.
    private var reservedBriefs: Set<String> = []
    private var shuttingDown = false

    init(agent: MissionAgent, store: MissionStore, root: String, voices: [LeaderVoice] = [],
         now: @escaping () -> Date = Date.init, exists: @escaping (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
         random: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.agent = agent
        self.store = store
        self.root = root
        self.voices = voices
        self.now = now
        self.exists = exists
        self.random = random
        var file = MissionStore.restarted(store.load())
        var assigned = false
        for i in file.missions.indices where file.missions[i].leader == nil {
            let inUse = file.missions.compactMap(\.leader)
            file.missions[i].leader = LeaderPicker.pick(voices: voices, inUse: inUse, random: random)
            assigned = true
        }
        missions = file.missions
        nextNumber = file.nextNumber
        if assigned { save() }
    }

    // MARK: Reading

    /// Where the teams' folders and md briefs live.
    var missionsRoot: String { root }

    /// A card is blinking: a question waits, or a result or fault Josh hasn't looked at.
    var needsAttention: Bool {
        missions.contains(where: \.wantsJosh)
    }

    var headerLabel: String {
        let live = missions.filter(\.status.isLive).count
        return "\(live) RUNNING · \(missions.count - live) FINISHED"
    }

    /// One line per card for Dax's briefing. "(new)" marks a finish she hasn't been told about.
    func briefingLines() -> [String] {
        missions.map { m in
            let new = m.reported ? "" : " (new)"
            let state: String
            switch m.status {
            case .queued: state = "queued"
            case .running:
                let doing = activity[m.id].map { ", " + $0.trimmingCharacters(in: CharacterSet(charactersIn: "…")) } ?? ""
                state = "running" + doing
            case .waiting: state = "waiting for approval: " + (questions[m.id]?.first?.label ?? "a tool")
            case .done: state = "finished\(new): " + (m.result?.summary ?? "")
            case .fault: state = "failed\(new): " + (m.error ?? "")
            case .ended: state = "cancelled"
            case .interrupted: state = "interrupted by a restart"
            }
            let team = m.leader.map { " (\($0.name)'s team)" } ?? ""
            return "\(m.id) \(m.title)\(team): \(state)"
        }
    }

    // MARK: Josh and Dax

    func start(title: String, description: String, brief: String) -> StartOutcome {
        let id = "M\(nextNumber)"
        nextNumber += 1
        let started = now()
        let folder = MissionFolder.path(root: root, title: title, on: started, exists: exists)
        let leader = LeaderPicker.pick(voices: voices, inUse: missions.compactMap(\.leader), random: random)
        missions.append(AwayMission(id: id, title: title, description: description, brief: brief, folder: folder,
                                    sessionID: nil, status: .queued, started: started, finished: nil, result: nil,
                                    error: nil, seen: false, reported: false, held: [], leader: leader))
        do {
            // The day folder first: the team's md brief lands beside its scratch folder, not inside it.
            try FileManager.default.createDirectory(atPath: MissionFolder.day(root: root, on: started), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        } catch {
            let reason = "Couldn't make its folder: \(error.localizedDescription)"
            finish(id, fault: reason)
            // start_mission's answer tells Dax, so the briefing doesn't announce it again.
            update(id) { $0.reported = true }
            save()
            return .failed(id, reason: reason)
        }
        let outcome = schedule(id, prompt: MissionPrompt.first(brief: brief, folder: folder), resume: nil)
        save()
        return outcome
    }

    func message(id: String, text: String) -> MessageOutcome {
        guard let m = mission(id) else { return .unknown }
        if m.status.isLive {
            update(id) { $0.held.append(text) }
            save()
            return .held
        }
        rerun(m, prompt: text)
        return .sent
    }

    /// RESUME on a card that faulted, was cancelled, or was cut off by a restart.
    func resume(id: String) {
        guard let m = mission(id), [.fault, .ended, .interrupted].contains(m.status) else { return }
        rerun(m, prompt: MissionPrompt.restarted)
    }

    func cancel(id: String) -> Bool {
        if let t = talks[id] {
            if t.phase == .answering { return stopTalk(id: id) }
            talks.removeValue(forKey: id)
            talking[id] = nil
            runs[id] = nil
            appendLeaderDebrief(id, visible: t.reply)
            questions[id] = nil
            activity[id] = nil
            update(id) {
                $0.status = .ended
                $0.finished = now()
            }
            agent.cancel(id: id)
            save()
            onTalkEnded?(id, .stopped)
            startQueued()
            return true
        }
        guard let m = mission(id), m.status.isLive else { return false }
        queue.removeAll { $0.id == id }
        let wasRunning = m.status != .queued
        questions[id] = nil
        activity[id] = nil
        update(id) {
            $0.status = .ended
            $0.finished = now()
        }
        if wasRunning { agent.cancel(id: id) }
        save()
        startQueued()
        return true
    }

    func watch(_ id: String?) {
        watching = id
    }

    func talk(id: String, text: String) -> TalkOutcome {
        guard let m = mission(id) else { return .unavailable }
        guard !m.status.isLive else { return .busy }
        guard let session = m.sessionID else { return .unavailable }
        let snapshot = TalkSnapshot(status: m.status, error: m.error, result: m.result,
                                    finished: m.finished, seen: m.seen, reported: m.reported, checked: m.checked)
        update(id) { $0.debrief = AwayMission.trimmed($0.debrief + [DebriefLine(speaker: .josh, text: text)]) }
        let leaderName = m.leader?.name ?? "Leader"
        let token = launch(id, prompt: MissionPrompt.talk(leader: leaderName, text: text), resume: session, mode: .talk(leader: leaderName))
        talks[id] = Talk(token: token, snapshot: snapshot)
        talking[id] = .answering
        activity[id] = Self.talkingActivity
        save()
        return .started
    }

    @discardableResult
    func stopTalk(id: String) -> Bool {
        guard let t = talks[id], t.phase == .answering else { return false }
        talks.removeValue(forKey: id)
        talking[id] = nil
        runs[id] = nil
        activity[id] = nil
        if let open = questions.removeValue(forKey: id) {
            open.forEach { agent.answer(id: id, $0, allow: false) }
        }
        appendLeaderDebrief(id, visible: t.reply)
        restore(id, t.snapshot)
        agent.cancel(id: id)
        save()
        onTalkEnded?(id, .stopped)
        startQueued()
        return true
    }

    /// CLEAR on a finished card. Its folder stays.
    func close(id: String) {
        guard let m = mission(id), !m.status.isLive else { return }
        missions.removeAll { $0.id == id }
        questions[id] = nil
        activity[id] = nil
        save()
    }

    func acknowledge(id: String) {
        guard mission(id)?.seen == false else { return }
        update(id) { $0.seen = true }
        save()
    }

    func toggleCheck(id: String, index: Int) {
        guard let m = mission(id), let count = m.result?.assumptions.count, (0..<count).contains(index) else { return }
        update(id) { copy in
            var set = Set(copy.checked.filter { (0..<count).contains($0) })
            if set.contains(index) { set.remove(index) } else { set.insert(index) }
            copy.checked = set.sorted()
        }
        save()
    }

    func approve(id: String) { answerOldest(id, allow: true) }
    func deny(id: String) { answerOldest(id, allow: false) }

    /// ALWAYS ALLOW: approve the oldest question and hand it back so its rule can be saved. Nil when none waits.
    @discardableResult
    func approveAlways(id: String) -> PermissionRequest? {
        guard var open = questions[id], !open.isEmpty else { return nil }
        let request = open.removeFirst()
        agent.answer(id: id, request, allow: true)
        settle(id, open)
        return request
    }

    /// ALWAYS ALLOW from a card or the debrief display: approve, then let the app save the rule.
    func alwaysAllow(id: String) {
        guard let request = approveAlways(id: id) else { return }
        onAlwaysAllow?(request)
    }

    /// After a rule is saved: answer the other open questions it now covers.
    func approveSavedRules(_ rules: [String]) {
        for id in Array(questions.keys) {
            guard var open = questions[id] else { continue }
            let matching = open.filter { AllowRules.matches($0, rules) }
            guard !matching.isEmpty else { continue }
            let ids = Set(matching.map(\.requestID))
            for request in matching {
                NSLog("Ready Room: AUTO-ALLOWED %@ (saved rule)", AllowRules.rule(for: request) ?? request.label)
                agent.answer(id: id, request, allow: true)
            }
            open.removeAll { ids.contains($0.requestID) }
            settle(id, open)
        }
    }

    /// Dax has been told about every finish so far.
    func markReported() {
        guard missions.contains(where: { !$0.status.isLive && !$0.reported }) else { return }
        missions = missions.map { m in
            guard !m.status.isLive else { return m }
            var copy = m
            copy.reported = true
            return copy
        }
        save()
    }

    /// Quitting: open questions get a no, every run is stopped, and the file keeps them live so the next launch
    /// shows them interrupted.
    func shutdown() {
        shuttingDown = true
        for (id, open) in questions {
            open.forEach { agent.answer(id: id, $0, allow: false) }
        }
        questions = [:]
        agent.cancelAll()
        save()
    }

    // MARK: Runs

    /// Runs now if there's room, or joins the queue.
    private func schedule(_ id: String, prompt: String, resume: String?) -> StartOutcome {
        if runningCount < Self.maxRunning {
            launch(id, prompt: prompt, resume: resume)
            return .running(id)
        }
        queue.append((id, prompt, resume))
        update(id) {
            $0.status = .queued
            $0.finished = nil
            $0.error = nil
        }
        return .queued(id, ahead: queue.count - 1)
    }

    /// A finished mission runs again: resuming its conversation with `prompt` and anything held, or from the brief
    /// when it never got one.
    private func rerun(_ m: AwayMission, prompt: String) {
        let text = (m.held + [prompt]).joined(separator: "\n\n")
        update(m.id) { $0.held = [] }
        if let session = m.sessionID {
            _ = schedule(m.id, prompt: text, resume: session)
        } else {
            _ = schedule(m.id, prompt: MissionPrompt.first(brief: m.brief, folder: m.folder), resume: nil)
        }
        save()
    }

    private var runningCount: Int { missions.filter { $0.status == .running || $0.status == .waiting }.count }

    @discardableResult
    private func launch(_ id: String, prompt: String, resume: String?, mode: MissionRunMode = .work) -> UUID {
        let token = UUID()
        guard let m = mission(id) else { return token }
        runs[id] = token
        update(id) {
            $0.status = .running
            $0.finished = nil
            $0.error = nil
        }
        let agent = self.agent
        let root = self.root
        // The team's md brief, in its day folder, named by stardate, commander and what it's about: fixed at
        // start, so reruns and debrief edits keep landing in the same file.
        let stardate = Stardate.string(on: m.started)
        let briefFile = MissionFolder.briefFile(root: root, title: m.title, commander: m.leader?.name, on: m.started) { path in
            if reservedBriefs.contains(path) { return true }
            guard exists(path) else { return false }
            // This mission's own brief (its frontmatter names it) is not a collision.
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return true }
            let named = MissionDebrief.metadata(in: text)?.missionNumber
            return MissionLog.normalizedMissionNumber(named) != m.id
        }
        reservedBriefs.insert(briefFile)
        Task { [weak self] in
            let outcome: Result<ClaudeTurn, Error>
            do {
                outcome = .success(try await agent.run(
                    id: id, prompt: prompt, resume: resume, folder: m.folder, briefFile: briefFile, stardate: stardate,
                    leader: m.leader?.name, mode: mode,
                    permissions: { [weak self] in self?.heard(id, token, $0) },
                    progress: { [weak self] in self?.progressed(id, token, $0) }))
            } catch {
                outcome = .failure(error)
            }
            self?.ended(id, token, outcome, prompt: prompt, resume: resume)
        }
        return token
    }

    private func startQueued() {
        while runningCount < Self.maxRunning, !queue.isEmpty {
            let next = queue.removeFirst()
            guard mission(next.id)?.status == .queued else { continue }
            launch(next.id, prompt: next.prompt, resume: next.resume)
        }
        save()
    }

    private func ended(_ id: String, _ token: UUID, _ outcome: Result<ClaudeTurn, Error>, prompt: String, resume: String?) {
        guard runs[id] == token, !shuttingDown else { return }
        runs[id] = nil
        activity[id] = nil
        questions[id] = nil
        if let t = talks.removeValue(forKey: id) {
            talking[id] = nil
            guard let m = mission(id), m.status == .running || m.status == .waiting else { return startQueued() }
            if resume != nil, case .success(let turn) = outcome, turn.isStaleResume {
                appendLeaderDebrief(id, visible: t.reply)
                restore(id, t.snapshot)
                save()
                onTalkEnded?(id, .failed("This team's conversation is gone from this Mac."))
                startQueued()
                return
            }
            let end: TalkEnd
            switch outcome {
            case .success(let turn):
                if let session = turn.sessionID ?? turn.result?.sessionID { update(id) { $0.sessionID = session } }
                if let r = turn.result, r.isError {
                    let msg = r.errors.first ?? (r.text.isEmpty ? r.subtype : r.text)
                    appendLeaderDebrief(id, visible: t.reply)
                    if t.phase == .answering { restore(id, t.snapshot) } else { finish(id, fault: msg) }
                    end = .failed(msg)
                } else {
                    let full = turn.result?.text ?? turn.streamedText
                    appendLeaderDebrief(id, visible: t.reply.isEmpty ? full : t.reply)
                    if let block = MissionResult.block(in: full) {
                        finish(id, result: block)
                        if watching == id { update(id) { $0.seen = true; $0.reported = true } }
                        let afterVisible = FenceGate.visible(t.afterLastTool).trimmingCharacters(in: .whitespacesAndNewlines)
                        let fullVisible = FenceGate.visible(full).trimmingCharacters(in: .whitespacesAndNewlines)
                        let report = !afterVisible.isEmpty ? afterVisible : (!fullVisible.isEmpty ? fullVisible : block.summary)
                        end = .changed(report: report)
                    } else {
                        restore(id, t.snapshot)
                        end = .answered
                    }
                }
            case .failure(ClaudeRunError.cancelled):
                appendLeaderDebrief(id, visible: t.reply)
                if t.phase == .answering {
                    restore(id, t.snapshot)
                } else {
                    update(id) {
                        $0.status = .ended
                        $0.finished = now()
                    }
                }
                end = .stopped
            case .failure(let error):
                let msg = Self.describe(error)
                appendLeaderDebrief(id, visible: t.reply)
                if t.phase == .answering { restore(id, t.snapshot) } else { finish(id, fault: msg) }
                end = .failed(msg)
            }
            if let after = mission(id), after.status == .done, !after.held.isEmpty, let session = after.sessionID {
                update(id) { $0.held = [] }
                launch(id, prompt: after.held.joined(separator: "\n\n"), resume: session)
            }
            save()
            onTalkEnded?(id, end)
            startQueued()
            return
        }
        guard let m = mission(id), m.status == .running || m.status == .waiting else { return startQueued() }
        if resume != nil, case .success(let turn) = outcome, turn.isStaleResume {
            // Claude Code no longer has the conversation (old transcripts get cleaned up): start over from the
            // brief, with whatever was being said. RESUME's "carry on" means nothing in a new conversation.
            update(id) { $0.sessionID = nil }
            let brief = MissionPrompt.first(brief: m.brief, folder: m.folder)
            launch(id, prompt: prompt == MissionPrompt.restarted ? brief : brief + "\n\n" + prompt, resume: nil)
            return save()
        }
        switch outcome {
        case .success(let turn):
            if let session = turn.sessionID ?? turn.result?.sessionID { update(id) { $0.sessionID = session } }
            if let r = turn.result, r.isError {
                finish(id, fault: r.errors.first ?? (r.text.isEmpty ? r.subtype : r.text))
            } else {
                finish(id, result: MissionResult.parse(turn.result?.text ?? turn.streamedText))
            }
        case .failure(ClaudeRunError.cancelled):
            update(id) {
                $0.status = .ended
                $0.finished = now()
            }
        case .failure(let error):
            finish(id, fault: Self.describe(error))
        }
        if let after = mission(id), after.status == .done, !after.held.isEmpty, let session = after.sessionID {
            update(id) { $0.held = [] }
            launch(id, prompt: after.held.joined(separator: "\n\n"), resume: session)
        }
        save()
        startQueued()
    }

    private func finish(_ id: String, result: MissionResult) {
        update(id) {
            $0.status = .done
            $0.result = result
            $0.finished = now()
            $0.seen = false
            $0.reported = false
            $0.checked = []
        }
    }

    private func restore(_ id: String, _ s: TalkSnapshot) {
        update(id) {
            $0.status = s.status
            $0.error = s.error
            $0.result = s.result
            $0.finished = s.finished
            $0.seen = s.seen
            $0.reported = s.reported
            $0.checked = s.checked
        }
    }

    private func appendLeaderDebrief(_ id: String, visible raw: String) {
        let text = FenceGate.visible(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        update(id) { $0.debrief = AwayMission.trimmed($0.debrief + [DebriefLine(speaker: .leader, text: text)]) }
    }

    private func finish(_ id: String, fault: String) {
        update(id) {
            $0.status = .fault
            $0.error = fault
            $0.finished = now()
            $0.seen = false
            $0.reported = false
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ClaudeRunError.timedOut(let seconds): return "Stopped after \(seconds / 60) min"
        case ClaudeRunError.notFound: return "Claude Code wasn't found. Set dax.claudePath in config.json."
        case ClaudeRunError.noWorkdir(let path): return "Its folder is missing: \(path)"
        case ClaudeRunError.launchFailed(let m), ClaudeRunError.failed(let m): return m
        case ClaudeRunError.cancelled: return "Cancelled"
        default: return error.localizedDescription
        }
    }

    // MARK: Questions and progress

    private func heard(_ id: String, _ token: UUID, _ event: PermissionEvent) {
        switch event {
        case .asked(let request):
            guard runs[id] == token, let m = mission(id), m.status == .running || m.status == .waiting else {
                return agent.answer(id: id, request, allow: false)
            }
            if MissionPaths.autoApproves(request, root: root) {
                return agent.answer(id: id, request, allow: true)
            }
            if AllowRules.matches(request, allowExtra) {
                NSLog("Ready Room: AUTO-ALLOWED %@ (saved rule)", AllowRules.rule(for: request) ?? request.label)
                return agent.answer(id: id, request, allow: true)
            }
            questions[id, default: []].append(request)
            update(id) { $0.status = .waiting }
            save()
        case .withdrawn(let requestID):
            guard var open = questions[id] else { return }
            open.removeAll { $0.requestID == requestID }
            settle(id, open)
        }
    }

    private func answerOldest(_ id: String, allow: Bool) {
        guard var open = questions[id], !open.isEmpty else { return }
        let request = open.removeFirst()
        agent.answer(id: id, request, allow: allow)
        settle(id, open)
    }

    /// Stores what's still open; with nothing left, a waiting mission is running again.
    private func settle(_ id: String, _ open: [PermissionRequest]) {
        questions[id] = open.isEmpty ? nil : open
        if open.isEmpty, mission(id)?.status == .waiting { update(id) { $0.status = .running } }
        save()
    }

    private func progressed(_ id: String, _ token: UUID, _ progress: TurnProgress) {
        guard runs[id] == token else { return }
        if var t = talks[id], t.token == token {
            switch progress {
            case .session(let session):
                update(id) { $0.sessionID = session }
                save()
            case .tools(let calls):
                let wasAnswering = t.phase == .answering
                t.phase = .changing
                t.afterLastTool = ""
                talks[id] = t
                if wasAnswering { talking[id] = .changing }
                activity[id] = ToolStatus.line(calls)
                if wasAnswering { save() }
                onTalkProgress?(id, progress)
            case .text(let piece):
                t.reply += piece
                t.afterLastTool += piece
                talks[id] = t
                onTalkProgress?(id, progress)
            case .textDone:
                onTalkProgress?(id, progress)
            }
            return
        }
        switch progress {
        case .session(let session):
            // Kept straight away, so RESUME after a quit carries on in the same conversation.
            update(id) { $0.sessionID = session }
            save()
        case .tools(let calls):
            if let line = ToolStatus.line(calls) { activity[id] = line }
        case .text, .textDone:
            break
        }
    }

    // MARK: Cards

    private func mission(_ id: String) -> AwayMission? { missions.first { $0.id == id } }

    /// One card changed, published as one new value.
    private func update(_ id: String, _ change: (inout AwayMission) -> Void) {
        guard let i = missions.firstIndex(where: { $0.id == id }) else { return }
        var copy = missions[i]
        change(&copy)
        missions[i] = copy
    }

    private func save() {
        let toSave = missions.map { m -> AwayMission in
            guard let t = talks[m.id], t.phase == .answering else { return m }
            var copy = m
            copy.status = t.snapshot.status
            copy.error = t.snapshot.error
            copy.result = t.snapshot.result
            copy.finished = t.snapshot.finished
            copy.seen = t.snapshot.seen
            copy.reported = t.snapshot.reported
            copy.checked = t.snapshot.checked
            return copy
        }
        do {
            try store.save(MissionFile(nextNumber: nextNumber, missions: toSave))
        } catch {
            NSLog("Ready Room: couldn't save %@: %@", store.url.path, error.localizedDescription)
        }
    }
}
