import Foundation

// Runs one COMMS turn through the `claude` CLI in `dax.workdir`, resuming the ongoing conversation.
// Ready Room hands it the transcript on stdin and nothing else. Whatever the folder's .claude/settings.json
// allows runs; anything else is denied and comes back in the result's `permission_denials`. Ready Room never
// passes --dangerously-skip-permissions.

enum ClaudeRunError: Error, Equatable {
    case notFound
    case noWorkdir(String)
    case launchFailed(String)
    case timedOut(Int)
    case cancelled
    /// It exited without a result; the first line of what it printed to stderr.
    case failed(String)
}

/// What a turn produced.
struct ClaudeTurn: Equatable {
    let sessionID: String?
    let result: ClaudeResult?
    /// Her reply as it streamed, for when there's no result event.
    let streamedText: String
    let stderr: String

    /// `--resume` named a conversation Claude Code no longer has: it fails before doing anything.
    var isStaleResume: Bool {
        if let r = result { return r.isError && r.turns == 0 }
        return stderr.contains("No conversation found")
    }
}

@MainActor
final class ClaudeRunner: CommsAgent {
    /// Appended to Claude Code's system prompt for every COMMS turn. The persona stays in the working folder's
    /// CLAUDE.md, so a VoiceMode session in a terminal gets the same one.
    nonisolated static let spokenStyle = """
        You are talking with the user out loud through Ready Room's COMMS panel: they spoke their request, and \
        your reply is read aloud by a text-to-speech voice and shown as text. Answer in one to three short, \
        natural sentences unless they ask for more. Never read markdown, code, tables, file paths or a URL \
        aloud; say what it is instead. If a tool you need is denied, say plainly what you need approved.
        """

    var config: DaxConfig
    private var current: ClaudeProcess?
    private var resolved: (configured: String, path: String)?

    init(config: DaxConfig) {
        self.config = config
    }

    func send(_ prompt: String, resume: String?) async throws -> ClaudeTurn {
        let cfg = config
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cfg.workdir, isDirectory: &isDir), isDir.boolValue else {
            throw ClaudeRunError.noWorkdir(cfg.workdir)
        }
        let path = try await claudePath(cfg)
        let run = ClaudeProcess(executable: path, arguments: Self.arguments(resume: resume, spokenStyle: Self.spokenStyle),
                                workdir: cfg.workdir, prompt: prompt, timeout: cfg.turnTimeoutSeconds)
        current = run
        defer { if current === run { current = nil } }
        return try await run.result()
    }

    func cancel() {
        current?.cancel()
    }

    /// Resolved once per configured value: the login-shell fallback takes a moment.
    private func claudePath(_ cfg: DaxConfig) async throws -> String {
        if let r = resolved, r.configured == cfg.claudePath, FileManager.default.isExecutableFile(atPath: r.path) { return r.path }
        let configured = cfg.claudePath
        let home = FileManager.default.homeDirectoryForCurrentUser
        let found = await Task.detached {
            Self.resolve(configured: configured, home: home,
                         isExecutable: { FileManager.default.isExecutableFile(atPath: $0) },
                         loginShell: Self.loginShellLookup)
        }.value
        guard let found else { throw ClaudeRunError.notFound }
        resolved = (configured, found)
        return found
    }

    // MARK: Pure parts (tested)

    /// The prompt goes on stdin, so a transcript that starts with "-" can't be read as a flag.
    nonisolated static func arguments(resume: String?, spokenStyle: String) -> [String] {
        var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                    "--append-system-prompt", spokenStyle]
        if let resume { args += ["--resume", resume] }
        return args
    }

    /// `dax.claudePath`, then ~/.local/bin/claude (where Claude Code installs itself; the LaunchAgent's
    /// PATH doesn't include it), then whatever a login shell finds.
    nonisolated static func resolve(configured: String, home: URL, isExecutable: (String) -> Bool,
                                    loginShell: () -> String?) -> String? {
        if !configured.isEmpty, isExecutable(configured) { return configured }
        let local = home.appendingPathComponent(".local/bin/claude").path
        if isExecutable(local) { return local }
        let found = (loginShell() ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("/") }
        guard let found, isExecutable(found) else { return nil }
        return found
    }

    /// `zsh -lc 'command -v claude'`, given five seconds.
    nonisolated static func loginShellLookup() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "command -v claude"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning { p.terminate(); return nil }
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}

/// One `claude -p` process: feeds it the prompt, decodes its stdout line by line, and resolves once it has
/// exited and its output has been read to the end. All state lives on `queue`.
final class ClaudeProcess: @unchecked Sendable {
    private let queue = DispatchQueue(label: "ready-room.claude")
    private let process = Process()
    private let executable: String
    private let arguments: [String]
    private let workdir: String
    private let prompt: String
    private let timeout: TimeInterval

    private var lines = LineBuffer()
    private var sessionID: String?
    private var final: ClaudeResult?
    private var text = ""
    private var stderr = Data()
    private var outputDone = false
    private var exited = false
    private var cancelled = false
    private var timedOut = false
    private var continuation: CheckedContinuation<ClaudeTurn, Error>?

    init(executable: String, arguments: [String], workdir: String, prompt: String, timeout: TimeInterval) {
        self.executable = executable
        self.arguments = arguments
        self.workdir = workdir
        self.prompt = prompt
        self.timeout = timeout
    }

    func result() async throws -> ClaudeTurn {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.continuation = cont
                if self.cancelled { return self.finish(.failure(ClaudeRunError.cancelled)) }
                do {
                    try self.launch()
                } catch {
                    self.finish(.failure(ClaudeRunError.launchFailed(error.localizedDescription)))
                }
            }
        }
    }

    func cancel() {
        queue.async {
            self.cancelled = true
            self.stop()
        }
    }

    private func launch() throws {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: workdir, isDirectory: true)
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]
            .joined(separator: ":")
        process.environment = env

        let out = Pipe(), err = Pipe(), input = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = input
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil }
            self?.queue.async { self?.consume(data) }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            self?.queue.async { if (self?.stderr.count ?? 0) < 16_384 { self?.stderr.append(data) } }
        }
        process.terminationHandler = { [weak self] _ in
            self?.queue.async {
                self?.exited = true
                self?.complete()
            }
        }
        try process.run()
        input.fileHandleForWriting.write(Data(prompt.utf8))
        try? input.fileHandleForWriting.close()
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self, self.continuation != nil else { return }
            self.timedOut = true
            self.stop()
        }
    }

    /// SIGTERM, then SIGKILL if it hasn't gone in two seconds.
    private func stop() {
        guard process.isRunning else { return complete() }
        process.terminate()
        let pid = process.processIdentifier
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.process.isRunning == true { kill(pid, SIGKILL) }
        }
    }

    private func consume(_ data: Data) {
        if data.isEmpty {
            lines.finish().forEach(handle)
            outputDone = true
            return complete()
        }
        lines.append(data).forEach(handle)
    }

    private func handle(_ line: Data) {
        switch ClaudeEvent.decode(line) {
        case .started(let id)?: sessionID = id
        case .textDelta(let t)?: text += t
        case .result(let r)?: final = r
        default: break
        }
    }

    private func complete() {
        guard continuation != nil else { return }
        // Not launched (cancelled first), or both exited and read to the end.
        let launched = process.processIdentifier != 0
        guard !launched || (exited && outputDone) else { return }
        let err = String(decoding: stderr, as: UTF8.self)
        if cancelled { return finish(.failure(ClaudeRunError.cancelled)) }
        if timedOut { return finish(.failure(ClaudeRunError.timedOut(Int(timeout)))) }
        if final == nil && sessionID == nil && text.isEmpty {
            let first = err.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return finish(.failure(ClaudeRunError.failed(first ?? "claude exited with status \(process.terminationStatus)")))
        }
        finish(.success(ClaudeTurn(sessionID: sessionID ?? final?.sessionID, result: final, streamedText: text, stderr: err)))
    }

    private func finish(_ r: Result<ClaudeTurn, Error>) {
        guard let c = continuation else { return }
        continuation = nil
        c.resume(with: r)
    }
}
