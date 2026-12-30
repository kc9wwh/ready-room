import Foundation

// The two waits hidden from a turn: `claude` starts while you're still talking, and her voice plays as it's made.

let fastReplyTests: [(String, () throws -> Void)] = [
    ("testWAVStreamSplitsPieces", testWAVStreamSplitsPieces),
    ("testWAVStreamKeepsWhatItCantFrame", testWAVStreamKeepsWhatItCantFrame),
    ("testVoicePlaysPiecesAsTheyArrive", testVoicePlaysPiecesAsTheyArrive),
    ("testVoiceHushDropsLaterPieces", testVoiceHushDropsLaterPieces),
    ("testVoiceErrorMidStreamStillRunsOut", testVoiceErrorMidStreamStillRunsOut),
    ("testListeningPreparesClaude", testListeningPreparesClaude),
    ("testUnsentTurnsDiscardClaude", testUnsentTurnsDiscardClaude),
    ("testRunnerUsesThePreparedProcess", testRunnerUsesThePreparedProcess),
    ("testRunnerReplacesAMismatchedProcess", testRunnerReplacesAMismatchedProcess),
    ("testRunnerReplacesADeadProcess", testRunnerReplacesADeadProcess),
    ("testRunnerCancelStopsThePreparedProcess", testRunnerCancelStopsThePreparedProcess),
    ("testPreparedClockStartsAtThePrompt", testPreparedClockStartsAtThePrompt),
]

private func wav(_ n: Int) -> Data { WAV.encode(pcm16: [Int16](repeating: Int16(n), count: n), sampleRate: 24_000) }

func testWAVStreamSplitsPieces() {
    let whole = wav(10) + wav(300) + wav(7)
    for size in [1, 5, 50, 333, whole.count] {
        var stream = WAVStream()
        var out: [Data] = []
        var at = 0
        while at < whole.count {
            out += stream.append(whole.subdata(in: at..<min(at + size, whole.count)))
            at += size
        }
        check(out == [wav(10), wav(300), wav(7)], "\(size)-byte reads gave \(out.map(\.count))")
        check(stream.finish() == nil, "\(size): leftovers")
    }
}

func testWAVStreamKeepsWhatItCantFrame() {
    // A streamed header may give its size as 0 or 0xFFFFFFFF: everything up to the end is one WAV.
    for size in [Data([0, 0, 0, 0]), Data([255, 255, 255, 255])] {
        var open = wav(20)
        open.replaceSubrange(4..<8, with: size)
        var stream = WAVStream()
        check(stream.append(open).isEmpty, "cut an unsized WAV")
        check(stream.finish() == open, "lost an unsized WAV")
    }
    var junk = WAVStream()
    check(junk.append(Data("not audio at all".utf8)).isEmpty && junk.finish() == Data("not audio at all".utf8), "junk dropped")
}

/// Speech handed over a piece at a time by the test.
@MainActor private final class PieceSpeech: CommsSpeech {
    private(set) var asked: [String] = []
    private var play: ((Data) throws -> Void)?
    private var done: CheckedContinuation<Void, Error>?
    var isWaiting: Bool { done != nil }
    func transcribe(_ wav: Data) async throws -> String { "" }
    func speak(_ text: String, play: @escaping @MainActor (Data) throws -> Void) async throws {
        asked.append(text)
        self.play = play
        try await withCheckedThrowingContinuation { done = $0 }
    }
    func piece() { try? play?(WAV.encode(pcm16: [0, 0], sampleRate: 24_000)) }
    func end(_ error: Error? = nil) {
        let d = done
        done = nil
        if let error { d?.resume(throwing: error) } else { d?.resume() }
    }
}

func testVoicePlaysPiecesAsTheyArrive() {
    onMain {
        let speech = PieceSpeech(), player = FakePlayer()
        player.holdFinish = true
        let voice = CommsVoice(speech: speech, player: player)
        voice.say("One sentence.")
        voice.say("Another one.")
        check(spin { speech.isWaiting }, "not asked")
        speech.piece()
        check(player.enqueued == 1 && voice.isPlaying, "first piece waited for the rest")
        speech.piece()
        check(player.enqueued == 2 && speech.asked.count == 1, "second piece \(player.enqueued), asked \(speech.asked)")
        speech.end()
        check(spin { speech.asked.count == 2 && speech.isWaiting }, "next sentence not made")
        speech.end()
        player.playOut()
        check(spin { !voice.isBusy }, "still busy")
    }
}

func testVoiceHushDropsLaterPieces() {
    onMain {
        let speech = PieceSpeech(), player = FakePlayer()
        player.holdFinish = true
        let voice = CommsVoice(speech: speech, player: player)
        voice.say("One sentence.")
        check(spin { speech.isWaiting }, "not asked")
        speech.piece()
        voice.hush()
        speech.piece()
        speech.end()
        spin(0.05) { false }
        check(player.enqueued == 1 && !voice.isPlaying && voice.error == nil, "played after hush: \(player.enqueued)")
    }
}

func testVoiceErrorMidStreamStillRunsOut() {
    onMain {
        let speech = PieceSpeech(), player = FakePlayer()
        player.holdFinish = true
        let voice = CommsVoice(speech: speech, player: player)
        voice.say("One sentence.")
        check(spin { speech.isWaiting }, "not asked")
        speech.piece()
        speech.end(MLXAudioError.offline)
        check(spin { voice.error != nil }, "error lost")
        let drained = Box(false)
        Task { @MainActor in
            await voice.drain()
            drained.value = true
        }
        player.playOut()
        check(spin { drained.value }, "drain hung after an error mid-sentence")
    }
}

// MARK: When the model asks for it

func testListeningPreparesClaude() {
    onMain {
        let rig = CommsRig()
        try? rig.sessions.save(DaxSession(id: "s-old", started: rig.clock.value, workdir: "/Users/you/repos/dax"))
        rig.model.toggle()
        check(rig.agent.prepared == ["s-old"], "not prepared while listening: \(rig.agent.prepared)")
        rig.model.toggle()
        check(spin { rig.model.state == .standby }, "turn didn't finish")
        check(rig.agent.calls.map(\.resume) == ["s-old"] && rig.agent.prepared.count == 1, "calls \(rig.agent.calls)")

        // A tap shorter than the hold starts nothing.
        let tap = CommsRig()
        tap.model.hotkeyPressed()
        check(tap.agent.prepared.isEmpty, "a press alone started claude")
        tap.model.hotkeyReleased()
        spin(HoldToTalk.minimumHold + 0.1) { false }
        check(tap.agent.prepared.isEmpty, "a tap started claude")
    }
}

func testUnsentTurnsDiscardClaude() {
    onMain {
        let silent = CommsRig()
        silent.speech.transcript = " "
        silent.talk()
        check(spin { if case .error = silent.model.state { return true }; return false }, "state \(silent.model.state)")
        check(silent.agent.discarded == 1, "left running after an empty transcript")

        let short = CommsRig()
        short.recorder.tooShort = true
        short.talk()
        check(short.agent.discarded == 1, "left running after a short recording")
    }
}

// MARK: The runner, against a stand-in `claude`

private struct FakeCLI {
    let dir: URL
    var starts: [String] { lines("starts") }
    var prompts: [String] { lines("prompts") }

    /// Logs its arguments when it starts and each prompt it reads. `body` runs before it reads.
    init(_ body: String = "") throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("rr-warm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = """
            #!/bin/bash
            trap 'echo stopped >> "\(dir.path)/stops"; exit 143' TERM
            echo "$*" | tr '\\n' ' ' >> "\(dir.path)/starts"; echo >> "\(dir.path)/starts"
            \(body)
            read -r said || exit 0
            printf '%s\\n' "$said" >> "\(dir.path)/prompts"
            echo '{"type":"system","subtype":"init","session_id":"s-warm"}'
            echo '{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":5,"result":"ok","session_id":"s-warm","permission_denials":[]}'

            """
        let url = dir.appendingPathComponent("claude")
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    func lines(_ name: String) -> [String] {
        ((try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    @MainActor func runner(timeout: Double = 30) -> ClaudeRunner {
        var cfg = DaxConfig(json: [:], home: dir)
        cfg.claudePath = dir.appendingPathComponent("claude").path
        cfg.workdir = dir.path
        cfg.turnTimeoutSeconds = timeout
        return ClaudeRunner(config: cfg)
    }
}

@MainActor private func send(_ runner: ClaudeRunner, _ prompt: String, resume: String?) -> Result<ClaudeTurn, Error>? {
    let out = Box<Result<ClaudeTurn, Error>?>(nil)
    Task { @MainActor in
        do { out.value = .success(try await runner.send(prompt, resume: resume, permissions: { _ in }, progress: { _ in })) } catch { out.value = .failure(error) }
    }
    spin(8) { out.value != nil }
    return out.value
}

@MainActor private func succeeded(_ r: Result<ClaudeTurn, Error>?) -> Bool {
    if case .success(let t)? = r { return t.result?.text == "ok" }
    return false
}

func testRunnerUsesThePreparedProcess() throws {
    let cli = try FakeCLI()
    onMain {
        let runner = cli.runner()
        runner.prepare(resume: "s-1")
        check(spin(5) { cli.starts.count == 1 }, "didn't start early")
        check(cli.prompts.isEmpty, "prompted early")
        check(succeeded(send(runner, "hello", resume: "s-1")), "turn failed")
        check(cli.starts.count == 1 && cli.prompts.count == 1 && cli.prompts[0].contains("hello"), "starts \(cli.starts.count), prompts \(cli.prompts)")
        // The next turn has nothing prepared, and starts its own.
        check(succeeded(send(runner, "again", resume: "s-1")) && cli.starts.count == 2, "second turn")
        // Sent before the early start has finished: still one process.
        runner.prepare(resume: "s-1")
        check(succeeded(send(runner, "quick", resume: "s-1")) && cli.starts.count == 3, "starts \(cli.starts.count)")
    }
}

func testRunnerReplacesAMismatchedProcess() throws {
    let cli = try FakeCLI()
    onMain {
        let runner = cli.runner()
        runner.prepare(resume: "s-1")
        check(spin(5) { cli.starts.count == 1 }, "didn't start early")
        check(succeeded(send(runner, "hello", resume: nil)), "turn failed")
        check(cli.starts.count == 2 && !cli.starts[1].contains("--resume"), "used the wrong conversation: \(cli.starts.count)")
        check(cli.prompts.count == 1, "prompts \(cli.prompts)")
    }
}

func testRunnerReplacesADeadProcess() throws {
    // The first start quits before it's asked anything.
    let cli = try FakeCLI(#"[ -e "$0.ran" ] || { touch "$0.ran"; exit 1; }"#)
    onMain {
        let runner = cli.runner()
        runner.prepare(resume: nil)
        check(spin(5) { cli.starts.count == 1 }, "didn't start early")
        spin(0.3) { false }
        check(succeeded(send(runner, "hello", resume: nil)) && cli.starts.count == 2, "not replaced: \(cli.starts.count)")
    }
}

func testRunnerCancelStopsThePreparedProcess() throws {
    let cli = try FakeCLI()
    onMain {
        for stop in [{ (r: ClaudeRunner) in r.cancel() }, { (r: ClaudeRunner) in r.discardPrepared() }] {
            let before = cli.starts.count
            let runner = cli.runner()
            runner.prepare(resume: nil)
            check(spin(5) { cli.starts.count == before + 1 }, "didn't start early")
            stop(runner)
            // SIGTERM ends bash's `read`, with or without the trap having run.
            check(spin(5) { cli.lines("stops").count == before + 1 }, "left running")
        }
        check(cli.prompts.isEmpty, "prompted \(cli.prompts)")
    }
}

func testPreparedClockStartsAtThePrompt() throws {
    let cli = try FakeCLI()
    onMain {
        let runner = cli.runner(timeout: 1)
        runner.prepare(resume: nil)
        check(spin(5) { cli.starts.count == 1 }, "didn't start early")
        // Talking for longer than the turn's limit.
        spin(1.4) { false }
        check(succeeded(send(runner, "hello", resume: nil)) && cli.starts.count == 1, "the wait for you counted: \(cli.starts.count)")
    }
}
