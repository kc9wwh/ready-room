import Foundation

let claudeProcessTests: [(String, () throws -> Void)] = [
    ("testProcessAnswersPermissionLive", testProcessAnswersPermissionLive),
    ("testProcessCrashIsAFailure", testProcessCrashIsAFailure),
    ("testProcessClockPausesWhileAsking", testProcessClockPausesWhileAsking),
    ("testProcessTimesOutAndDrainsAHeldPipe", testProcessTimesOutAndDrainsAHeldPipe),
    ("testProcessStaleResumeOnlyOnStderr", testProcessStaleResumeOnlyOnStderr),
    ("testProcessIgnoresQuestionsAfterTheResult", testProcessIgnoresQuestionsAfterTheResult),
    ("testProcessFinishesAtTheResult", testProcessFinishesAtTheResult),
    ("testProcessErrorResultWaitsForExit", testProcessErrorResultWaitsForExit),
    ("testProcessStoppedIfItWontExit", testProcessStoppedIfItWontExit),
    ("testStopAllStopsAtOnce", testStopAllStopsAtOnce),
    ("testStopAllKillsWhatIgnoresTerm", testStopAllKillsWhatIgnoresTerm),
    ("testProcessStreamsProgress", testProcessStreamsProgress),
]

// ClaudeProcess against a stand-in `claude`: a bash script that speaks the same stream-json, so the stdin
// handshake, the time limit and the exit paths run for real without the CLI.

private let fakeInit = #"{"type":"system","subtype":"init","session_id":"s-fake"}"#
private let fakeResult = #"{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":5,"result":"done","session_id":"s-fake","permission_denials":[]}"#
private let fakeAsk = #"{"type":"control_request","request_id":"r1","request":{"subtype":"can_use_tool","tool_name":"Write","input":{"file_path":"/tmp/x","content":"hi"},"tool_use_id":"tu1"}}"#

/// A script that reads your request, asks for Write, and puts the answer's behavior in the result text.
/// It exits only once stdin closes, and leaves a child holding stdout, like a tool that outlives the turn.
private let askingScript = """
    read -r said
    case "$said" in *'"type":"user"'*) ;; *) echo "no user message: $said" >&2; exit 3 ;; esac
    echo '\(fakeInit)'
    echo '\(fakeAsk)'
    read -r answer
    behavior=$(printf '%s' "$answer" | sed -n 's/.*"behavior":"\\([a-z]*\\)".*/\\1/p')
    printf '{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":5,"result":"%s","session_id":"s-fake","permission_denials":[]}\\n' "$behavior"
    cat >/dev/null
    sleep 3 &
    """

private func fakeClaude(_ body: String) throws -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rr-fake-claude-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("claude")
    try ("#!/bin/bash\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url.path
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [PermissionEvent] = []
    func add(_ e: PermissionEvent) { lock.lock(); events.append(e); lock.unlock() }
    var all: [PermissionEvent] { lock.lock(); defer { lock.unlock() }; return events }
}

/// Runs a turn to the end on the main run loop; nil if it took longer than `limit`.
@MainActor
private func finish(_ run: ClaudeProcess, limit: TimeInterval = 8) -> Result<ClaudeTurn, Error>? {
    let out = Box<Result<ClaudeTurn, Error>?>(nil)
    Task { @MainActor in
        do { out.value = .success(try await run.result()) } catch { out.value = .failure(error) }
    }
    spin(limit) { out.value != nil }
    return out.value
}

private func process(_ path: String, timeout: TimeInterval, _ permissions: @escaping @Sendable (PermissionEvent) -> Void) -> ClaudeProcess {
    ClaudeProcess(executable: path, arguments: [], workdir: FileManager.default.temporaryDirectory.path,
                  prompt: "write it", timeout: timeout, permissions: permissions)
}

func testProcessAnswersPermissionLive() throws {
    let path = try fakeClaude(askingScript)
    for allow in [true, false] {
        onMain {
            let asked = Asked()
            let holder = Box<ClaudeProcess?>(nil)
            let run = process(path, timeout: 20) { e in
                asked.add(e)
                if case .asked(let r) = e { holder.value?.answer(r, allow: allow) }
            }
            holder.value = run
            let started = Date()
            guard case .success(let turn)? = finish(run) else { return check(false, "allow \(allow): turn didn't finish") }
            check(turn.result?.text == (allow ? "allow" : "deny"), "answer sent \(String(describing: turn.result?.text))")
            check(turn.sessionID == "s-fake", "session \(String(describing: turn.sessionID))")
            guard case .asked(let r)? = asked.all.first else { return check(false, "never asked: \(asked.all)") }
            check(r.requestID == "r1" && r.toolUseID == "tu1" && r.detail == "/tmp/x", "request \(r)")
            // stdin closed after the result (or it would never exit), and the child holding stdout didn't keep it.
            check(Date().timeIntervalSince(started) < 2.8, "waited on the held pipe: \(Date().timeIntervalSince(started))s")
        }
    }
}

func testProcessCrashIsAFailure() throws {
    // A session started, then it died without a result.
    let path = try fakeClaude("read -r said\necho '\(fakeInit)'\necho 'Error: the model went away' >&2\nexit 2")
    onMain {
        let result = finish(process(path, timeout: 20) { _ in })
        guard case .failure(let e)? = result else { return check(false, "crash read as \(String(describing: result))") }
        check(e as? ClaudeRunError == .failed("Error: the model went away"), "error \(e)")
    }
}

func testProcessClockPausesWhileAsking() throws {
    let path = try fakeClaude(askingScript)
    onMain {
        let holder = Box<ClaudeProcess?>(nil)
        // A one-second limit, and an answer after two: the wait for you doesn't count.
        let run = process(path, timeout: 1) { e in
            if case .asked(let r) = e {
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { holder.value?.answer(r, allow: true) }
            }
        }
        holder.value = run
        let result = finish(run)
        guard case .success(let turn)? = result else { return check(false, "timed out while asking: \(String(describing: result))") }
        check(turn.result?.text == "allow", "result \(String(describing: turn.result))")
    }
}

func testProcessTimesOutAndDrainsAHeldPipe() throws {
    // Hangs without asking anything; once it's stopped, the sleep it was waiting on still has stdout.
    let path = try fakeClaude("read -r said\necho '\(fakeInit)'\nsleep 5")
    onMain {
        let started = Date()
        let result = finish(process(path, timeout: 0.5) { _ in })
        guard case .failure(let e)? = result else { return check(false, "no timeout: \(String(describing: result))") }
        check(e as? ClaudeRunError == .timedOut(0), "error \(e)")
        check(Date().timeIntervalSince(started) < 3.5, "waited for the held pipe: \(Date().timeIntervalSince(started))s")
    }
}

func testProcessStaleResumeOnlyOnStderr() throws {
    // No result event, just the message on stderr and a failed exit: still a stale resume, so COMMS retries fresh.
    let path = try fakeClaude("read -r said\necho 'No conversation found with session ID: 6b0c7a43' >&2\nexit 1")
    onMain {
        let result = finish(process(path, timeout: 20) { _ in })
        guard case .success(let turn)? = result else { return check(false, "stale resume read as \(String(describing: result))") }
        check(turn.isStaleResume && turn.result == nil, "turn \(turn)")
    }
}

func testProcessIgnoresQuestionsAfterTheResult() throws {
    // Once the result is in, stdin is closed and nothing can answer, so a late question isn't shown.
    let result = #"{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":5,"result":"done","session_id":"s-fake","permission_denials":[]}"#
    let path = try fakeClaude("read -r said\necho '\(fakeInit)'\necho '\(result)'\necho '\(fakeAsk)'\ncat >/dev/null")
    onMain {
        let asked = Asked()
        guard case .success(let turn)? = finish(process(path, timeout: 20) { asked.add($0) }) else { return check(false, "turn failed") }
        check(turn.result?.text == "done" && asked.all.isEmpty, "late question shown: \(asked.all)")
    }
}

/// Waits on the main run loop for `run.exited(within:)`; the seconds it took, or nil past `limit`.
@MainActor
private func waitForExit(_ run: ClaudeProcess, within: TimeInterval, limit: TimeInterval = 6) -> TimeInterval? {
    let started = Date()
    let done = Box<TimeInterval?>(nil)
    Task { @MainActor in
        await run.exited(within: within)
        done.value = Date().timeIntervalSince(started)
    }
    spin(limit) { done.value != nil }
    return done.value
}

func testProcessFinishesAtTheResult() throws {
    // Claude Code takes most of a second after its result to save the conversation and exit. Her reply
    // doesn't wait for that; the next turn does.
    let path = try fakeClaude("read -r said\necho '\(fakeInit)'\necho '\(fakeResult)'\nsleep 2")
    onMain {
        let run = process(path, timeout: 20) { _ in }
        let started = Date()
        guard case .success(let turn)? = finish(run) else { return check(false, "turn failed") }
        let answered = Date().timeIntervalSince(started)
        check(turn.result?.text == "done" && turn.sessionID == "s-fake", "turn \(turn)")
        check(answered < 1.5, "waited for the exit: \(answered)s")
        guard waitForExit(run, within: 10) != nil else { return check(false, "exit never seen") }
        check(Date().timeIntervalSince(started) >= 1.9, "exit reported early: \(Date().timeIntervalSince(started))s")
        // Already gone: no wait at all.
        check((waitForExit(run, within: 10) ?? 99) < 0.5, "waited again on an exited process")
    }
}

func testProcessErrorResultWaitsForExit() throws {
    // An error result may be a stale --resume whose message reaches stderr after it, so that turn still waits.
    let errorResult = #"{"type":"result","subtype":"error_during_execution","is_error":true,"num_turns":0,"duration_ms":5,"result":"","session_id":"s-fake","permission_denials":[]}"#
    let path = try fakeClaude("read -r said\necho '\(errorResult)'\nsleep 0.3\necho 'No conversation found with session ID: 6b0c7a43' >&2\nexit 1")
    onMain {
        guard case .success(let turn)? = finish(process(path, timeout: 20) { _ in }) else { return check(false, "turn failed") }
        check(turn.isStaleResume, "stderr after the error result missed: \(turn)")
    }
}

func testProcessStoppedIfItWontExit() throws {
    // Hangs after its result: stopped once the wait runs out, so the next turn isn't held up for good.
    let path = try fakeClaude("read -r said\necho '\(fakeResult)'\nexec sleep 30")
    onMain {
        let run = process(path, timeout: 60) { _ in }
        guard case .success? = finish(run) else { return check(false, "turn failed") }
        guard let waited = waitForExit(run, within: 0.3) else { return check(false, "never stopped") }
        check(waited < 3, "stopping took \(waited)s")
    }
}

/// Starts a stand-in that writes its pid and then sleeps, and returns the run and that pid.
@MainActor private func sleeper(_ body: String) throws -> (ClaudeProcess, pid_t) {
    let pidFile = FileManager.default.temporaryDirectory.appendingPathComponent("rr-pid-\(UUID().uuidString)").path
    let path = try fakeClaude("echo $$ > '\(pidFile)'\n" + body)
    let run = process(path, timeout: 60) { _ in }
    Task.detached { _ = try? await run.result() }
    let read = { pid_t(((try? String(contentsOfFile: pidFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) }
    guard (spin(5) { read() != nil }), let pid = read() else { throw ClaudeRunError.failed("stand-in never started") }
    return (run, pid)
}

/// Quitting: Ready Room exits right after, so the stop can't wait for each run's queue. A mission left running
/// after a quit carried on for 40 seconds, its questions failing, and wrote into the conversation RESUME used.
func testStopAllStopsAtOnce() throws {
    try onMain {
        let (run, pid) = try sleeper("exec sleep 30")
        ClaudeProcess.stopAll([run], within: 1)
        check(kill(pid, 0) != 0, "still running when stopAll returned")
    }
}

func testStopAllKillsWhatIgnoresTerm() throws {
    try onMain {
        let (run, pid) = try sleeper("trap '' TERM\nexec sleep 30")
        let start = Date()
        ClaudeProcess.stopAll([run], within: 0.3)
        check(spin(2) { kill(pid, 0) != 0 }, "survived SIGKILL")
        check(Date().timeIntervalSince(start) < 2, "took \(Date().timeIntervalSince(start))s")
    }
}

private final class Progressed: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [TurnProgress] = []
    func add(_ e: TurnProgress) { lock.lock(); events.append(e); lock.unlock() }
    var all: [TurnProgress] { lock.lock(); defer { lock.unlock() }; return events }
}

func testProcessStreamsProgress() throws {
    // Words, a tool call, then more words: the deltas and the call come out as they stream, and the second
    // block starts with a blank line, in the progress and in streamedText alike.
    func delta(_ t: String) -> String {
        #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"\#(t)"}}}"#
    }
    let tool = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"tu1","name":"Read","input":{"file_path":"/tmp/notes.md"}}]}}"#
    let textDone = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Found it."}]}}"#
    let script = ["read -r said", "echo '\(fakeInit)'", "echo '\(delta("Let me "))'", "echo '\(delta("check."))'",
                  "echo '\(tool)'", "echo '\(delta("Found it."))'", "echo '\(textDone)'", "echo '\(fakeResult)'",
                  "cat >/dev/null"].joined(separator: "\n")
    let path = try fakeClaude(script)
    onMain {
        let seen = Progressed()
        let run = ClaudeProcess(executable: path, arguments: [], workdir: FileManager.default.temporaryDirectory.path,
                                prompt: "check", timeout: 20, permissions: { _ in }, progress: { seen.add($0) })
        guard case .success(let turn)? = finish(run) else { return check(false, "turn didn't finish") }
        let read = ToolCall(name: "Read", input: .object(["file_path": .string("/tmp/notes.md")]))
        check(seen.all == [.session("s-fake"), .text("Let me "), .text("check."), .tools([read]), .text("\n\nFound it."), .textDone],
              "progress \(seen.all)")
        check(turn.streamedText == "Let me check.\n\nFound it.", "streamed \(turn.streamedText.debugDescription)")
    }
}
