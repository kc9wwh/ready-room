import Foundation

enum MissionRunMode: Equatable {
    case work
    case talk(leader: String)
}

/// The system prompt appended to every mission run: nobody can answer it, so it decides, notes its
/// assumptions, never sends anything, and ends with a result block Ready Room reads (`MissionResult.parse`).
enum MissionRules {
    static func text(folder: String, briefFile: String, leader: String? = nil,
                     missionNumber: String? = nil, stardate: String? = nil) -> String {
        let intro: String
        if let leader = leader?.trimmingCharacters(in: .whitespacesAndNewlines), !leader.isEmpty {
            intro = "You are \(leader), leading an away team for Dax, Josh's assistant. This run shares Dax's folder for skills and tools, not her persona: you are \(leader), not Dax. Nobody can answer questions while you work: never ask, and never wait for an answer. When something is unclear, make the sensible call and note it as an assumption."
        } else {
            intro = "You are an away mission for Dax, Josh's assistant. Nobody can answer questions while you work: never ask, and never wait for an answer. When something is unclear, make the sensible call and note it as an assumption."
        }
        let metadata = """
        ---
        stardate: \(stardate ?? "unknown")
        mission_number: \(missionNumber ?? "M?")
        commander: \(leader ?? "Dax")
        summary: <one or two sentences: what you did and found>
        ---
        """
        return """
        \(intro)
        - Work only toward the brief. Scratch files stay in your folder: \(folder)
        - Write what you make for Josh to your md brief: \(briefFile) — even if the brief names another path — and edit it there when the work changes, rather than making new files.
        - Begin your md brief with this metadata block, then the full debrief under it:
        \(metadata)
        - Find the customer's label with the tools you have. For call evidence, use the gong-snippet skill.
        - Read with your MCP tools when you can. Your read-only MCP connectors (Slack, Gong, Pylon accounts and tickets/issues, Salesforce, Gmail, Calendar, Drive, GitHub, Fleet) are pre-approved without asking. When researching customers, accounts, wins, risks, or history, check all relevant sources you have — including Slack, Gong calls, Pylon accounts and tickets, and Salesforce — instead of stopping after one or two and listing the rest as unchecked gaps.
        - For a shell read, run one plain command per call, with no loops or pipes, so it doesn't wait for approval.
        - Never send, post, file, schedule or push anything. Prepare drafts and links instead.
        - Before drafting a GitHub issue, get the repo's current template with the issue_template tool and follow it over any template a skill carries.
        - To build a pre-filled GitHub issue link, call the issue_link tool. Don't run code to encode it.
        - When you're done, end your reply with a fenced block tagged mission-result holding JSON: {"summary": "<one short sentence: what you made or found>", "links": [{"label": "<one word, like Draft, Issue or Call>", "target": "<URL or absolute path>"}], "assumptions": ["<a guess Josh should check before using the result>"]}. List at most three assumptions, most important first, and leave out notes on how you worked.
        """
    }

    static func talk(leader: String) -> String {
        """
        You are \(leader), the leader of this away team, talking with Josh out loud about your team's work. This run shares Dax's folder for skills and tools, not her persona: you are \(leader) — never say you aren't \(leader), and you are not Dax or Claude.
        - Answer in one to three short spoken sentences, in the first person, from what your team did. You may ask him one short question.
        - Plain spoken prose only: no markdown, bullet lists, headings, links or file paths in what you say — it's read aloud, and the card already shows your links.
        - If he only asks something, answer it and don't add a mission-result block. This replaces the mission rules' closing block for these turns.
        - If he asks for a change, first say in one sentence what you'll do, then make it. When it's done, say in a sentence or two what changed, then end with a new mission-result block as the mission rules describe.
        - The mission rules still apply: never send, post, file or push anything.
        """
    }

    static func forRun(folder: String, briefFile: String, leader: String? = nil, missionNumber: String? = nil,
                       stardate: String? = nil, mode: MissionRunMode) -> String {
        switch mode {
        case .work: return text(folder: folder, briefFile: briefFile, leader: leader,
                               missionNumber: missionNumber, stardate: stardate)
        case .talk(let talkLeader):
            return text(folder: folder, briefFile: briefFile, leader: talkLeader,
                        missionNumber: missionNumber, stardate: stardate) + "\n\n" + talk(leader: talkLeader)
        }
    }
}

/// A mission run's `claude -p` arguments. The prompt goes on stdin, as for Dax; permission prompts come back
/// over stdio, so Ready Room approves writes in the mission's folder and sends the rest to its card.
enum MissionArguments {
    /// Missions can't ask Josh anything, and VoiceMode isn't theirs to use.
    static let disallowed = ["AskUserQuestion", "mcp__plugin_voicemode_voicemode__converse", "mcp__plugin_voicemode_voicemode__service"]

    static func make(resume: String?, model: String, effort: DaxEffort? = nil, rules: String, allow: [String], mcpConfig: String) -> [String] {
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--include-partial-messages", "--permission-prompt-tool", "stdio",
                    "--model", model]
        if let effort { args += ["--effort", effort.rawValue] }
        args += ["--append-system-prompt", rules,
                 "--allowedTools", allow.joined(separator: ","),
                 "--disallowedTools", disallowed.joined(separator: ","),
                 "--mcp-config", mcpConfig]
        if let resume { args += ["--resume", resume] }
        return args
    }
}

/// What a run is told.
enum MissionPrompt {
    static let restarted = "Ready Room restarted while you were working. Carry on where you left off."

    static func first(brief: String, folder: String) -> String {
        "\(brief)\n\nYour folder: \(folder)"
    }

    static func talk(leader: String, text: String) -> String {
        """
        <debrief leader="\(leader)">
        Spoken voice debrief with Josh. Answer as \(leader), the leader of this away team (never say you aren't \(leader), and you are not Dax or Claude). Speak in first person in one to three short natural sentences. Plain spoken prose only: no markdown, no bullet lists, no headings, no links, no file paths. Do not add a mission-result block unless Josh asks you to make a change.
        </debrief>

        \(text)
        """
    }
}

/// Runs each away mission as its own `claude -p` in Dax's folder, so it gets her skills, connectors and settings,
/// with the mission rules appended and its own MCP config for `issue_link` and `issue_template`.
@MainActor
final class MissionRunner: MissionAgent {
    var config: DaxConfig
    /// The path of a run's MCP config, or nil while Ready Room's mission server is down.
    private let missionConfig: (_ folder: String) -> String?
    private var runs: [String: ClaudeProcess] = [:]
    /// Each mission's last CLI: its run ended at the result, but it saves the conversation before it exits.
    private var saving: [String: ClaudeProcess] = [:]
    private var resolved: (configured: String, path: String)?

    init(config: DaxConfig, missionConfig: @escaping (_ folder: String) -> String?) {
        self.config = config
        self.missionConfig = missionConfig
    }

    func run(id: String, prompt: String, resume: String?, folder: String, briefFile: String, stardate: String,
             leader: String? = nil, mode: MissionRunMode,
             permissions: @escaping @MainActor (PermissionEvent) -> Void,
             progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn {
        let cfg = config
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cfg.workdir, isDirectory: &isDir), isDir.boolValue else {
            throw ClaudeRunError.noWorkdir(cfg.workdir)
        }
        guard let mcp = missionConfig(folder) else { throw ClaudeRunError.failed("Mission tools are offline") }
        let path = try await claudePath(cfg)
        // Two CLIs on one conversation at once could garble it: the last run finishes saving first.
        if let last = saving[id] {
            await last.exited(within: ClaudeRunner.saveGrace)
            if saving[id] === last { saving[id] = nil }
        }
        guard !Task.isCancelled else { throw ClaudeRunError.cancelled }
        let args = MissionArguments.make(resume: resume, model: cfg.missionModel, effort: cfg.missionEffort,
                                         rules: MissionRules.forRun(folder: folder, briefFile: briefFile, leader: leader,
                                                                    missionNumber: id, stardate: stardate, mode: mode),
                                         allow: cfg.allow + cfg.allowExtra, mcpConfig: mcp)
        let run = ClaudeProcess(executable: path, arguments: args, workdir: cfg.workdir, prompt: prompt,
                                timeout: cfg.missionTimeoutMinutes * 60,
                                permissions: { event in DispatchQueue.main.async { MainActor.assumeIsolated { permissions(event) } } },
                                progress: { event in DispatchQueue.main.async { MainActor.assumeIsolated { progress(event) } } })
        runs[id] = run
        saving[id] = run
        defer { if runs[id] === run { runs[id] = nil } }
        return try await withTaskCancellationHandler {
            try await run.result()
        } onCancel: {
            run.cancel()
        }
    }

    func answer(id: String, _ request: PermissionRequest, allow: Bool) {
        runs[id]?.answer(request, allow: allow)
    }

    func cancel(id: String) {
        runs[id]?.cancel()
    }

    /// Quitting: stops every run before Ready Room exits, waiting at most a second.
    func cancelAll() {
        ClaudeProcess.stopAll(Array(runs.values), within: 1)
    }

    /// As `ClaudeRunner` finds it, resolved once per configured value.
    private func claudePath(_ cfg: DaxConfig) async throws -> String {
        if let r = resolved, r.configured == cfg.claudePath, FileManager.default.isExecutableFile(atPath: r.path) { return r.path }
        let configured = cfg.claudePath
        let home = FileManager.default.homeDirectoryForCurrentUser
        let found = await Task.detached {
            ClaudeRunner.resolve(configured: configured, home: home,
                                 isExecutable: { FileManager.default.isExecutableFile(atPath: $0) },
                                 loginShell: ClaudeRunner.loginShellLookup)
        }.value
        guard let found else { throw ClaudeRunError.notFound }
        resolved = (configured, found)
        return found
    }
}
