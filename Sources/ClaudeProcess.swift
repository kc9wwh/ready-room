import Foundation

/// One `claude -p` process for one turn. It writes your request to stdin as a stream-json message and keeps
/// stdin open, so it can answer the CLI's permission prompts, until the result arrives. It decodes stdout
/// line by line, passing her reply's text and each tool call to `progress` as they stream, and resolves at a
/// successful result: the CLI takes most of a second more to save the
/// conversation and exit, which `exited(within:)` waits for before the next turn. Anything else resolves
/// once the process has exited and its output has been read. The turn's time limit stops while a question
/// waits for you. `prepare()` starts the process ahead of its prompt, so the CLI's start-up is over by the time
/// `result(prompt:)` gives it one. All state lives on `queue`.
final class ClaudeProcess: @unchecked Sendable {
    /// How long to wait for the rest of stdout after the process exits; a tool it started can hold the pipe open.
    static let drainGrace: TimeInterval = 1

    private let queue = DispatchQueue(label: "ready-room.claude")
    private let process = Process()
    private let executable: String
    private let arguments: [String]
    private let workdir: String
    private var prompt: String?
    private let timeout: TimeInterval
    private let permissions: @Sendable (PermissionEvent) -> Void
    private let progress: @Sendable (TurnProgress) -> Void

    private var input: FileHandle?
    private var lines = LineBuffer()
    private var sessionID: String?
    private var final: ClaudeResult?
    private var text = ""
    /// A tool call or the end of a text block came after the last text: the next text starts with a blank line.
    private var breakBeforeText = false
    private var stderr = Data()
    private var outputDone = false
    private var errorDone = false
    /// stdout and stderr, so their handlers can be let go if a child keeps the pipes open.
    private var readers: [FileHandle] = []
    private var exited = false
    private var cancelled = false
    private var timedOut = false
    private var deadline: TurnDeadline?
    private var timerGeneration = 0
    /// Questions sent to the panel and not yet answered.
    private var asking: Set<String> = []
    private var continuation: CheckedContinuation<ClaudeTurn, Error>?
    private var exitWaiters: [CheckedContinuation<Void, Never>] = []

    init(executable: String, arguments: [String], workdir: String, prompt: String?, timeout: TimeInterval,
         permissions: @escaping @Sendable (PermissionEvent) -> Void,
         progress: @escaping @Sendable (TurnProgress) -> Void = { _ in }) {
        self.executable = executable
        self.arguments = arguments
        self.workdir = workdir
        self.prompt = prompt
        self.timeout = timeout
        self.permissions = permissions
        self.progress = progress
    }

    func result() async throws -> ClaudeTurn {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.continuation = cont
                if self.cancelled { return self.finish(.failure(ClaudeRunError.cancelled)) }
                do {
                    if self.process.processIdentifier == 0 { try self.launch() }
                    self.sendPrompt()
                    // A prepared process may have gone already.
                    self.complete()
                } catch {
                    self.finish(.failure(ClaudeRunError.launchFailed(error.localizedDescription)))
                }
            }
        }
    }

    /// Starts the process now; it waits for `result(prompt:)`. If it can't start, that will try again and say why.
    func prepare() {
        queue.async {
            guard !self.cancelled, self.process.processIdentifier == 0 else { return }
            try? self.launch()
        }
    }

    /// Runs the turn of a prepared process.
    func result(prompt: String) async throws -> ClaudeTurn {
        queue.async { self.prompt = prompt }
        return try await result()
    }

    /// Prepared, and still there to be asked something.
    func isWaiting() async -> Bool {
        await withCheckedContinuation { cont in
            queue.async {
                cont.resume(returning: self.process.processIdentifier != 0 && !self.exited && !self.cancelled)
            }
        }
    }

    func cancel() {
        queue.async {
            self.cancelled = true
            self.stop()
        }
    }

    /// Resolves once the process has exited, at once if it never started. One still running after `limit`
    /// is stopped.
    func exited(within limit: TimeInterval) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async {
                guard self.process.processIdentifier != 0, !self.exited else { return cont.resume() }
                self.exitWaiters.append(cont)
                self.queue.asyncAfter(deadline: .now() + limit) {
                    if !self.exited { self.stop() }
                }
            }
        }
    }

    /// Your yes or no to a question this process asked; anything else is ignored.
    func answer(_ request: PermissionRequest, allow: Bool) {
        queue.async {
            guard self.asking.remove(request.requestID) != nil else { return }
            self.write(allow ? ClaudeInput.allow(request) : ClaudeInput.deny(request))
            if self.asking.isEmpty { self.resumeClock() }
        }
    }

    // MARK: Running

    private func launch() throws {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: workdir, isDirectory: true)
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]
            .joined(separator: ":")
        process.environment = env

        let out = Pipe(), err = Pipe(), stdin = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = stdin
        // A write after claude has gone fails with EPIPE instead of killing Ready Room with SIGPIPE.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil }
            self?.queue.async { self?.consume(data) }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil }
            self?.queue.async { self?.consumeError(data) }
        }
        readers = [out.fileHandleForReading, err.fileHandleForReading]
        process.terminationHandler = { [weak self] _ in
            self?.queue.async { self?.exitedNow() }
        }
        try process.run()
        input = stdin.fileHandleForWriting
    }

    /// The turn starts here, and so does its time limit.
    private func sendPrompt() {
        write(ClaudeInput.user(prompt ?? ""))
        deadline = TurnDeadline(limit: timeout, start: Date())
        scheduleTimeout()
    }

    private func exitedNow() {
        exited = true
        closeInput()
        let waiters = exitWaiters
        exitWaiters = []
        waiters.forEach { $0.resume() }
        complete()
        // Finish with what was read if the pipes don't close soon after.
        queue.asyncAfter(deadline: .now() + Self.drainGrace) { [weak self] in
            guard let self, !(self.outputDone && self.errorDone) else { return }
            self.readers.forEach { $0.readabilityHandler = nil }
            if !self.outputDone { self.lines.finish().forEach(self.handle) }
            self.outputDone = true
            self.errorDone = true
            self.complete()
        }
    }

    /// Quitting: SIGTERM to every run now, on the caller's thread, then SIGKILL to any still running after
    /// `limit`. `cancel()` hops to each run's queue, which an app that's exiting never gets to, so a run would
    /// carry on after Ready Room had gone.
    static func stopAll(_ runs: [ClaudeProcess], within limit: TimeInterval) {
        let live = runs.filter { $0.process.processIdentifier > 0 && $0.process.isRunning }
        live.forEach { $0.process.terminate() }
        let end = Date().addingTimeInterval(limit)
        while live.contains(where: { $0.process.isRunning }), Date() < end { usleep(20_000) }
        for run in live where run.process.isRunning { kill(run.process.processIdentifier, SIGKILL) }
        live.forEach { $0.cancel() }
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

    private func write(_ data: Data) {
        guard let input else { return }
        do {
            try input.write(contentsOf: data)
        } catch {
            closeInput()
        }
    }

    private func closeInput() {
        try? input?.close()
        input = nil
    }

    // MARK: Output

    private func consume(_ data: Data) {
        guard !outputDone else { return }
        if data.isEmpty {
            lines.finish().forEach(handle)
            outputDone = true
            return complete()
        }
        lines.append(data).forEach(handle)
    }

    private func consumeError(_ data: Data) {
        guard !errorDone else { return }
        if data.isEmpty {
            errorDone = true
            return complete()
        }
        if stderr.count < 16_384 { stderr.append(data) }
    }

    private func handle(_ line: Data) {
        switch ClaudeEvent.decode(line) {
        case .started(let id)?:
            sessionID = id
            progress(.session(id))
        case .textDelta(let t)?:
            guard final == nil, !t.isEmpty else { return }
            let piece = breakBeforeText && !text.isEmpty ? "\n\n" + t : t
            breakBeforeText = false
            text += piece
            progress(.text(piece))
        case .toolUse(let calls)?:
            guard final == nil else { return }
            breakBeforeText = true
            progress(.tools(calls))
        case .textDone?:
            guard final == nil else { return }
            breakBeforeText = true
            progress(.textDone)
        case .result(let r)?:
            final = r
            // The turn is over; with stdin closed, claude exits.
            closeInput()
            complete()
        case .permissionRequest(let r)?:
            // After the result stdin is closed, so nothing could answer it.
            guard final == nil, input != nil else { return }
            guard !cancelled, !timedOut else { return write(ClaudeInput.deny(r)) }
            asking.insert(r.requestID)
            pauseClock()
            permissions(.asked(r))
        case .controlRequest(let id, let subtype)?:
            write(ClaudeInput.unsupported(requestID: id, subtype: subtype))
        case .controlCancel(let id)?:
            guard asking.remove(id) != nil else { return }
            permissions(.withdrawn(requestID: id))
            if asking.isEmpty { resumeClock() }
        default:
            break
        }
    }

    // MARK: Time limit

    private func pauseClock() {
        deadline?.pause(at: Date())
        timerGeneration += 1
    }

    private func resumeClock() {
        deadline?.resume(at: Date())
        scheduleTimeout()
    }

    private func scheduleTimeout() {
        timerGeneration += 1
        let generation = timerGeneration
        let left = deadline?.remaining(at: Date()) ?? timeout
        queue.asyncAfter(deadline: .now() + left) { [weak self] in
            // Also stops a CLI that won't exit after its result, when no next turn comes to stop it.
            guard let self, generation == self.timerGeneration, !self.exited, self.deadline?.isPaused == false else { return }
            self.timedOut = true
            self.stop()
        }
    }

    // MARK: Finishing

    private func complete() {
        guard continuation != nil else { return }
        // Never launched: only a cancel gets here, and the process has no exit status to read.
        guard process.processIdentifier != 0 else { return finish(.failure(ClaudeRunError.cancelled)) }
        // A successful result is the whole turn. Otherwise wait until it has exited and both pipes have been
        // read to the end: an error result may be a stale --resume whose message comes on stderr after it.
        let answered = final.map { !$0.isError } ?? false
        guard answered || (exited && outputDone && errorDone) else { return }
        if cancelled { return finish(.failure(ClaudeRunError.cancelled)) }
        // Out of time before the result. After it, the limit only stops a CLI that won't exit; the turn stands.
        if timedOut && final == nil { return finish(.failure(ClaudeRunError.timedOut(Int(timeout)))) }
        let err = String(decoding: stderr, as: UTF8.self)
        let turn = ClaudeTurn(sessionID: sessionID ?? final?.sessionID, result: final, streamedText: text, stderr: err)
        // No result: it crashed or quit early, even if it got as far as starting a session. A stale --resume
        // still comes back as a turn, so the caller can start a new conversation.
        if final == nil && !turn.isStaleResume && (process.terminationStatus != 0 || (sessionID == nil && text.isEmpty)) {
            let first = err.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return finish(.failure(ClaudeRunError.failed(first ?? "claude exited with status \(process.terminationStatus)")))
        }
        finish(.success(turn))
    }

    private func finish(_ r: Result<ClaudeTurn, Error>) {
        guard let c = continuation else { return }
        continuation = nil
        c.resume(with: r)
    }
}
