import Foundation

let commsSupportTests: [(String, () throws -> Void)] = [
    ("testDaxConfigDefaults", testDaxConfigDefaults),
    ("testDaxConfigParses", testDaxConfigParses),
    ("testMissionDefaults", testMissionDefaults),
    ("testAllowReadsGitHubWithGh", testAllowReadsGitHubWithGh),
    ("testMissionKeysParse", testMissionKeysParse),
    ("testMissionTimeoutCap", testMissionTimeoutCap),
    ("testModelAndEffortParse", testModelAndEffortParse),
    ("testArgumentsPassModelAndEffort", testArgumentsPassModelAndEffort),
    ("testAllowFindsGongScript", testAllowFindsGongScript),
    ("testDaxConfigLegacyPauseSpotifyFallback", testDaxConfigLegacyPauseSpotifyFallback),
    ("testWAVRoundTrip", testWAVRoundTrip),
    ("testWAVDecodesMLXAudioReply", testWAVDecodesMLXAudioReply),
    ("testTranscriptionRequest", testTranscriptionRequest),
    ("testSpeechRequest", testSpeechRequest),
    ("testClaudeArguments", testClaudeArguments),
    ("testArgumentsWithMissions", testArgumentsWithMissions),
    ("testMissionGuideSaysHowToRedo", testMissionGuideSaysHowToRedo),
    ("testMissionGuideSaysToUseThePanel", testMissionGuideSaysToUseThePanel),
    ("testArgumentsWithoutMissions", testArgumentsWithoutMissions),
    ("testDaxTurnsReadFreely", testDaxTurnsReadFreely),
    ("testAllowReadsGoogle", testAllowReadsGoogle),
    ("testAllowReadsEveryConnector", testAllowReadsEveryConnector),
    ("testAllowHasNoWrites", testAllowHasNoWrites),
    ("testRunnerPassesAllowToDax", testRunnerPassesAllowToDax),
    ("testOpsPanelFloatAndLingerRules", testOpsPanelFloatAndLingerRules),
    ("testOpsPanelAutoOpenRule", testOpsPanelAutoOpenRule),
    ("testClaudePathOrder", testClaudePathOrder),
]

private let home = URL(fileURLWithPath: "/Users/you", isDirectory: true)

func testDaxConfigDefaults() {
    let d = DaxConfig(json: [:], home: home)
    check(!d.enabled, "COMMS is opt-in")
    check(d.name == "DAX" && d.hotkey == "ctrl+option+d", "name/hotkey")
    check(d.workdir == "/Users/you/repos/dax", "workdir \(d.workdir)")
    check(d.voice == "/Users/you/.voicemode/voices/dax", "voice \(d.voice)")
    check(d.mlxAudioURL == "http://127.0.0.1:8890/v1", "mlx-audio \(d.mlxAudioURL)")
    check(d.sttModel == "mlx-community/parakeet-tdt-0.6b-v3" && d.ttsModel == "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-4bit", "models")
    check(d.maxRecordSeconds == 60 && d.turnTimeoutSeconds == 300 && d.autoCloseSeconds == 8, "times")
    check(d.newSessionDaily && d.duckMedia && d.duckVolume == MediaDuck.defaultVolume && d.claudePath.isEmpty, "flags")
    check(d.briefing, "Ready Room's briefing goes to her unless turned off")
    check(!DaxConfig(json: ["briefing": false], home: home).briefing, "briefing off")
}

func testMissionDefaults() {
    let d = DaxConfig(json: [:], home: home)
    check(d.missionModel == "sonnet" && d.missionTimeoutMinutes == 30, "mission model \(d.missionModel), timeout \(d.missionTimeoutMinutes)")
    check(d.allow == DaxConfig.defaultAllow && !d.allow.isEmpty, "allow \(d.allow)")
    check(d.allow.contains("mcp__ready-room-mission__issue_link") && d.allow.contains("Skill"), "issue_link and Skill allowed")
    check(!d.allow.contains { $0.contains("python3 -c") }, "python3 -c allowed")
}

/// A live mission reached for `gh issue list` rather than the GitHub MCP tools; that read shouldn't wait on a card.
func testAllowReadsGitHubWithGh() {
    let allow = DaxConfig.defaultAllow
    for rule in ["Bash(gh issue list:*)", "Bash(gh issue view:*)", "Bash(gh search issues:*)", "Bash(gh label list:*)"] {
        check(allow.contains(rule), "missing \(rule)")
    }
    let writes = ["create", "edit", "close", "comment", "delete", "merge", "api", "reopen", "transfer", "lock"]
    let gh = allow.filter { $0.hasPrefix("Bash(gh ") }
    check(!gh.contains { rule in writes.contains { rule.contains(" \($0)") } }, "gh write allowed: \(gh)")
}

func testMissionKeysParse() {
    let d = DaxConfig(json: ["missionModel": "opus", "missionTimeoutMinutes": 2, "allow": ["X"]], home: home)
    check(d.missionModel == "opus" && d.missionTimeoutMinutes == 5 && d.allow == ["X"],
          "parsed \(d.missionModel) \(d.missionTimeoutMinutes) \(d.allow)")
}

func testMissionTimeoutCap() {
    check(DaxConfig(json: ["missionTimeoutMinutes": 999], home: home).missionTimeoutMinutes == 240, "cap")
}

func testModelAndEffortParse() {
    let d = DaxConfig(json: [:], home: home)
    check(d.model.isEmpty && d.effort == nil && d.missionEffort == nil, "model/effort defaults")
    let set = DaxConfig(json: ["model": "opus", "effort": " High ", "missionEffort": "xhigh"], home: home)
    check(set.model == "opus" && set.effort == .high && set.missionEffort == .xhigh, "parsed \(set.model) \(String(describing: set.effort))")
    let bad = DaxConfig(json: ["model": " ", "effort": "maximum", "missionEffort": 3], home: home)
    check(bad.model.isEmpty && bad.effort == nil && bad.missionEffort == nil, "invalid values ignored")
}

func testArgumentsPassModelAndEffort() {
    let args = ClaudeRunner.arguments(resume: nil, spokenStyle: "S", model: "opus", effort: .high)
    check(Array(args.drop { $0 != "--model" }.prefix(2)) == ["--model", "opus"], "model: \(args)")
    check(Array(args.drop { $0 != "--effort" }.prefix(2)) == ["--effort", "high"], "effort: \(args)")
    let plain = ClaudeRunner.arguments(resume: nil, spokenStyle: "S")
    check(!plain.contains("--model") && !plain.contains("--effort"), "flags without settings: \(plain)")
}

func testAllowFindsGongScript() throws {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("gong-home-\(UUID().uuidString)")
    let scripts = temp.appendingPathComponent(".claude/skills/synced/abc/gong-snippet/scripts")
    try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
    let script = scripts.appendingPathComponent("gong_link.py").path
    try Data("print()".utf8).write(to: URL(fileURLWithPath: script))
    let d = DaxConfig(json: [:], home: temp)
    check(d.allow == DaxConfig.defaultAllow + ["Bash(python3 \(script):*)", "Bash(python \(script):*)",
                                             "Bash(python3 -I \(script):*)", "Bash(python -I \(script):*)"],
          "allow \(d.allow.suffix(4))")
    check(DaxConfig(json: ["allow": ["X"]], home: temp).allow == ["X"], "configured list replaced")
}

func testDaxConfigParses() {
    let d = DaxConfig(json: [
        "enabled": true, "name": "Jadzia", "workdir": "~/work/dax/", "claudePath": "~/bin/claude",
        "hotkey": "cmd+shift+space", "mlxAudioURL": "http://127.0.0.1:9000/v1/", "voice": "/opt/voices/dax",
        "maxRecordSeconds": 900, "turnTimeoutSeconds": 1, "autoCloseSeconds": -4, "newSessionDaily": false, "duckMedia": false, "duckVolume": 0.35,
    ], home: home)
    check(d.enabled && d.name == "JADZIA", "enabled/name \(d.name)")
    check(d.workdir == "/Users/you/work/dax", "tilde and trailing slash: \(d.workdir)")
    check(d.claudePath == "/Users/you/bin/claude", "claudePath \(d.claudePath)")
    check(d.voice == "/opt/voices/dax", "absolute voice path kept")
    check(d.mlxAudioURL == "http://127.0.0.1:9000/v1", "trailing slash: \(d.mlxAudioURL)")
    check(d.maxRecordSeconds == 300, "record cap clamped: \(d.maxRecordSeconds)")
    check(d.turnTimeoutSeconds == 30, "timeout clamped: \(d.turnTimeoutSeconds)")
    check(d.autoCloseSeconds == 0, "auto close clamped: \(d.autoCloseSeconds)")
    check(!d.newSessionDaily && !d.duckMedia && d.duckVolume == 0.35, "flags and duckVolume")
    check(DaxConfig(json: ["duckVolume": -0.5], home: home).duckVolume == 0, "duckVolume min clamp")
    check(DaxConfig(json: ["duckVolume": 2.0], home: home).duckVolume == 1, "duckVolume max clamp")
}

func testDaxConfigLegacyPauseSpotifyFallback() {
    let legacyOff = DaxConfig(json: ["pauseSpotify": false], home: home)
    check(!legacyOff.duckMedia, "legacy pauseSpotify: false disables duckMedia")
    let overrideOn = DaxConfig(json: ["duckMedia": true, "pauseSpotify": false], home: home)
    check(overrideOn.duckMedia, "explicit duckMedia wins over legacy pauseSpotify")
}

func testWAVRoundTrip() {
    let samples: [Int16] = [0, 1000, -1000, .max, .min, 12]
    let data = WAV.encode(pcm16: samples, sampleRate: 16_000)
    check(data.count == 44 + samples.count * 2, "size \(data.count)")
    check(data.prefix(4) == Data("RIFF".utf8) && data[8..<12] == Data("WAVE".utf8), "header")
    guard let back = WAV.decode(data) else { return check(false, "didn't decode its own WAV") }
    check(back.sampleRate == 16_000, "rate \(back.sampleRate)")
    check(back.samples.count == samples.count, "count \(back.samples.count)")
    check(abs(back.samples[1] - Float(1000) / 32768) < 1e-6 && back.samples[4] == -1, "values \(back.samples)")
}

func testWAVDecodesMLXAudioReply() {
    // mlx-audio's speech reply: RIFF, a 16-byte fmt chunk (PCM, mono, 24 kHz, 16-bit), then data.
    var d = Data("RIFF".utf8) + le32(36 + 8 + 4) + Data("WAVE".utf8)
    d += Data("fmt ".utf8) + le32(16) + le16(1) + le16(1) + le32(24_000) + le32(48_000) + le16(2) + le16(16)
    d += Data("LIST".utf8) + le32(4) + Data("INFO".utf8)  // an extra chunk to skip
    d += Data("data".utf8) + le32(4) + le16(16384) + le16(UInt16(bitPattern: -16384))
    guard let a = WAV.decode(d) else { return check(false, "mlx-audio WAV didn't decode") }
    check(a.sampleRate == 24_000 && a.samples == [0.5, -0.5], "decoded \(a.sampleRate) \(a.samples)")

    var stereo = Data("RIFF".utf8) + le32(0) + Data("WAVE".utf8)
    stereo += Data("fmt ".utf8) + le32(16) + le16(1) + le16(2) + le32(8_000) + le32(32_000) + le16(4) + le16(16)
    stereo += Data("data".utf8) + le32(0xFFFF_FFFF) + le16(16384) + le16(0) // streamed size, two channels
    check(WAV.decode(stereo)?.samples == [0.25], "stereo mixdown with a streaming size: \(String(describing: WAV.decode(stereo)?.samples))")
    check(WAV.decode(Data("nope".utf8)) == nil, "garbage decoded")
}

private func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
private func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }

func testTranscriptionRequest() throws {
    let cfg = DaxConfig(json: [:], home: home)
    let req = MLXAudio.transcriptionRequest(wav: Data([1, 2, 3]), config: cfg, boundary: "BOUNDARY")
    check(req.url?.absoluteString == "http://127.0.0.1:8890/v1/audio/transcriptions", "url \(String(describing: req.url))")
    check(req.httpMethod == "POST", "method")
    check(req.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=BOUNDARY", "content type")
    let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
    check(body.contains("name=\"model\"\r\n\r\nmlx-community/parakeet-tdt-0.6b-v3\r\n"), "model field")
    // mlx-audio answers ndjson unless asked for json.
    check(body.contains("name=\"response_format\"\r\n\r\njson\r\n"), "response_format field")
    check(body.contains("name=\"file\"; filename=\"comms.wav\"\r\nContent-Type: audio/wav\r\n\r\n\u{1}\u{2}\u{3}\r\n"), "file part")
    check(body.hasSuffix("--BOUNDARY--\r\n"), "closing boundary")
    check(try MLXAudio.transcript(from: Data(#"{"text":"  Testing 123.  "}"#.utf8)) == "Testing 123.", "reply text trimmed")
}

func testSpeechRequest() throws {
    let cfg = DaxConfig(json: [:], home: home)
    let voice = VoiceProfile(refAudio: "/Users/you/.voicemode/voices/dax/default.wav", refText: "Well, that is interesting.")
    let req = try MLXAudio.speechRequest(text: "Hello, Josh.", config: cfg, voice: voice)
    check(req.url?.absoluteString == "http://127.0.0.1:8890/v1/audio/speech", "url \(String(describing: req.url))")
    check(req.value(forHTTPHeaderField: "Content-Type") == "application/json", "content type")
    let json = try JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? NSDictionary
    check(json == ["model": "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-4bit", "input": "Hello, Josh.",
                   "ref_audio": "/Users/you/.voicemode/voices/dax/default.wav", "ref_text": "Well, that is interesting.",
                   "response_format": "wav", "stream": true, "streaming_interval": 1.0], "body \(String(describing: json))")
}

func testClaudeArguments() {
    let fresh = ClaudeRunner.arguments(resume: nil, spokenStyle: "Speak briefly.")
    check(fresh.first == "-p", "print mode first: \(fresh)")
    check(Array(fresh.drop { $0 != "--output-format" }.prefix(2)) == ["--output-format", "stream-json"], "stream-json: \(fresh)")
    check(Array(fresh.drop { $0 != "--input-format" }.prefix(2)) == ["--input-format", "stream-json"], "stream-json in: \(fresh)")
    check(Array(fresh.drop { $0 != "--permission-prompt-tool" }.prefix(2)) == ["--permission-prompt-tool", "stdio"],
          "permission prompts come to Ready Room: \(fresh)")
    check(fresh.contains("--verbose") && fresh.contains("--include-partial-messages"), "verbose + partial: \(fresh)")
    check(Array(fresh.drop { $0 != "--append-system-prompt" }.prefix(2)) == ["--append-system-prompt", "Speak briefly."], "style: \(fresh)")
    check(!fresh.contains("--resume"), "resumed a fresh conversation")
    let resumed = ClaudeRunner.arguments(resume: "abc-123", spokenStyle: "Speak briefly.")
    check(Array(resumed.drop { $0 != "--resume" }.prefix(2)) == ["--resume", "abc-123"], "resume: \(resumed)")
    for args in [fresh, resumed] {
        check(!args.contains { $0.contains("dangerously") || $0.contains("permission-mode") || $0.contains("bypassPermissions")
                               || $0 == "--allowedTools" || $0 == "--permission-prompts" }, "permissions loosened: \(args)")
    }
    check(ClaudeRunner.spokenStyle.contains("markdown") && ClaudeRunner.spokenStyle.contains("URL"), "spoken style rules")
    check(ClaudeRunner.spokenStyle.contains("<ready-room>"), "she's told what the briefing block is")
    // The LOG shows her text: a link goes in under a short label, not as an encoded URL.
    check(ClaudeRunner.spokenStyle.contains("Markdown link with a short label"), "links in the shown text")
    // Dax's folder denies find -exec; Claude Code refuses it without asking, so there's nothing to approve.
    check(ClaudeRunner.spokenStyle.contains("one plain command per call") && ClaudeRunner.spokenStyle.contains("find -exec"),
          "shell rule")
}

func testArgumentsWithMissions() {
    let args = ClaudeRunner.arguments(resume: "abc-123", spokenStyle: "Speak briefly.", missions: "/t/d.json")
    check(Array(args.drop { $0 != "--mcp-config" }.prefix(2)) == ["--mcp-config", "/t/d.json"], "mcp config: \(args)")
    check(Array(args.drop { $0 != "--allowedTools" }.prefix(2)) == ["--allowedTools",
          "mcp__ready-room__start_mission,mcp__ready-room__list_missions,mcp__ready-room__message_mission,mcp__ready-room__cancel_mission,mcp__ready-room__show_panel"],
          "allowed: \(args)")
    check(Array(args.drop { $0 != "--append-system-prompt" }.prefix(2)) == ["--append-system-prompt", "Speak briefly.\n\n" + ClaudeRunner.missionGuide],
          "guide: \(args)")
    check(Array(args.drop { $0 != "--resume" }.prefix(2)) == ["--resume", "abc-123"], "resume: \(args)")
    check(ClaudeRunner.missionGuide.hasPrefix("Away missions: for anything that will take more than about a minute"), "guide text")
}

/// Asked to redo four prep missions, she started four new ones and left the old cards behind. The guide now
/// says a redo goes to the existing mission, and that she doesn't name save paths in her briefs.
func testMissionGuideSaysHowToRedo() {
    let guide = ClaudeRunner.missionGuide
    check(guide.contains("message_mission"), "guide doesn't name message_mission")
    check(guide.contains("Never start a second mission"), "guide allows duplicate missions")
    check(guide.contains("Don't name a save path"), "guide lets her name save paths")
}

/// Read the tables aloud once already; the guide names the tool and says the LOG isn't the panel.
func testMissionGuideSaysToUseThePanel() {
    let guide = ClaudeRunner.missionGuide
    check(guide.contains("show_panel"), "guide doesn't name show_panel")
    check(guide.contains("is not the panel"), "guide doesn't say the reply text isn't the panel")
    check(guide.contains("Never read a table"), "guide allows reading tables aloud")
}

func testArgumentsWithoutMissions() {
    let today = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                 "--permission-prompt-tool", "stdio", "--append-system-prompt", "Speak briefly."]
    check(ClaudeRunner.arguments(resume: nil, spokenStyle: "Speak briefly.", missions: nil) == today, "changed without missions")
}

/// Her own turns get the same read-only list as her missions, so a Gong or Gmail read doesn't wait for APPROVE.
func testDaxTurnsReadFreely() {
    let reads = ["mcp__claude_ai_Gong__get_transcript", "mcp__claude_ai_Gmail__list_drafts"]
    let args = ClaudeRunner.arguments(resume: nil, spokenStyle: "Speak briefly.", missions: "/t/d.json", allow: reads)
    check(Array(args.drop { $0 != "--allowedTools" }.prefix(2)) == ["--allowedTools", (ClaudeRunner.missionTools + reads).joined(separator: ",")],
          "allowed: \(args)")
    let alone = ClaudeRunner.arguments(resume: nil, spokenStyle: "Speak briefly.", missions: nil, allow: reads)
    check(Array(alone.drop { $0 != "--allowedTools" }.prefix(2)) == ["--allowedTools", reads.joined(separator: ",")]
          && !alone.contains("--mcp-config"), "without missions: \(alone)")
}

/// Mail, calendar and Drive reads were missing, so Dax's Gmail drafts check waited on APPROVE.
func testAllowReadsGoogle() {
    let tools = ["Gmail__search_threads", "Gmail__get_thread", "Gmail__get_message", "Gmail__list_drafts", "Gmail__get_draft",
                 "Google_Calendar__list_events", "Google_Calendar__get_event", "Google_Drive__search_files",
                 "Google_Drive__read_file_content", "Google_Docs__read_doc", "Google_Sheets__get_values",
                 "Google_Slides__read_presentation"]
    for tool in tools {
        check(DaxConfig.defaultAllow.contains("mcp__claude_ai_\(tool)"), "missing \(tool)")
    }
}

/// A live mission's first step, a Meetings search, waited on APPROVE: every connector's reads belong on the list.
func testAllowReadsEveryConnector() {
    let tools = ["Meetings__list_meetings", "Meetings__get_meeting", "Meetings__get_meeting_transcript", "Gong__generate_brief",
                 "Zoom_for_Claude__search_meetings", "Zoom_for_Claude__get_meeting_assets", "Zoom_for_Claude__recordings_list",
                 
                 "Pylon__get_issue_message", "Pylon__search_tasks", "Pylon__get_account_files",
                 "Claude_Docs__read", "Claude_Data__get_live_results", "Google_Drive__list_file_revisions"]
    for tool in tools {
        check(DaxConfig.defaultAllow.contains("mcp__claude_ai_\(tool)"), "missing \(tool)")
    }
}

/// Nothing on the list sends, changes or deletes anything.
func testAllowHasNoWrites() {
    let writes = ["send", "create", "update", "delete", "trash", "untrash", "forward", "reply", "share", "label", "unlabel",
                  "respond", "mark", "unmark", "apply", "append", "batch", "copy", "insert", "schedule", "save", "merge", "upload",
                  "run_live", "prepare_live", "request_access", "add", "remove", "set", "link", "publish", "snooze", "submit",
                  "redact", "download", "dispatch_task"]
    let tools = DaxConfig.defaultAllow.filter { $0.hasPrefix("mcp__") }.map { $0.components(separatedBy: "__").last ?? "" }
    let bad = tools.filter { t in t != "issue_link" && writes.contains { t.hasPrefix($0) } }
    check(bad.isEmpty, "writes allowed: \(bad)")
}

func testRunnerPassesAllowToDax() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rr-dax-allow-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let log = dir.appendingPathComponent("args").path
    let script = dir.appendingPathComponent("claude")
    try """
        #!/bin/bash
        printf '%s\\n' "$@" > "\(log)"
        read -r said
        echo '{"type":"system","subtype":"init","session_id":"s-dax"}'
        echo '{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":5,"result":"ok","session_id":"s-dax","permission_denials":[]}'

        """.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    onMain {
        let extra = "Write(/tmp/rr-extra.md)"
        var cfg = DaxConfig(json: ["allow": ["mcp__claude_ai_Gmail__list_drafts"], "allowExtra": [extra]], home: dir)
        cfg.claudePath = script.path
        cfg.workdir = dir.path
        let runner = ClaudeRunner(config: cfg)
        let done = Box(false)
        Task { @MainActor in
            _ = try? await runner.send("hi", resume: nil, permissions: { _ in }, progress: { _ in })
            done.value = true
        }
        check(spin(8) { done.value }, "turn didn't finish")
        let args = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").components(separatedBy: "\n")
        check(Array(args.drop { $0 != "--allowedTools" }.prefix(2)) == ["--allowedTools", "mcp__claude_ai_Gmail__list_drafts," + extra], "args \(args)")
    }
}

func testOpsPanelFloatAndLingerRules() {
    typealias F = CommsSidePanelFloat
    let now = Date(timeIntervalSince1970: 1_000)
    check(!F.opsPanelFloats(isOpen: false, hasPendingApprovals: true, lingerUntil: now + 8, now: now), "closed never floats")
    check(F.opsPanelFloats(isOpen: true, hasPendingApprovals: true, lingerUntil: nil, now: now), "approvals keep it in front")
    check(F.opsPanelFloats(isOpen: true, hasPendingApprovals: false, lingerUntil: now + 8, now: now + 7), "linger floats")
    check(!F.opsPanelFloats(isOpen: true, hasPendingApprovals: false, lingerUntil: now + 8, now: now + 8), "drops at the deadline")
    check(!F.opsPanelFloats(isOpen: true, hasPendingApprovals: false, lingerUntil: nil, now: now), "idle with no linger drops")

    check(F.opsPanelStartsLinger(wasOpen: false, isOpen: true, hadApprovals: false, hasApprovals: false, payloadChanged: false), "opened idle")
    check(F.opsPanelStartsLinger(wasOpen: true, isOpen: true, hadApprovals: true, hasApprovals: false, payloadChanged: false), "approval resolved")
    check(F.opsPanelStartsLinger(wasOpen: true, isOpen: true, hadApprovals: false, hasApprovals: false, payloadChanged: true), "payload updated")
    check(!F.opsPanelStartsLinger(wasOpen: true, isOpen: true, hadApprovals: false, hasApprovals: true, payloadChanged: false), "approval pending")
    check(!F.opsPanelStartsLinger(wasOpen: true, isOpen: true, hadApprovals: false, hasApprovals: false, payloadChanged: false), "nothing changed")
    check(!F.opsPanelStartsLinger(wasOpen: true, isOpen: false, hadApprovals: true, hasApprovals: false, payloadChanged: true), "closed")
}

func testOpsPanelAutoOpenRule() {
    typealias F = CommsSidePanelFloat
    check(F.opsPanelMayAutoOpen(slackOpen: false, txtOpen: false, tuiOpen: false), "nothing out: it opens")
    check(!F.opsPanelMayAutoOpen(slackOpen: true, txtOpen: false, tuiOpen: false), "Slack out: it stays closed")
    check(!F.opsPanelMayAutoOpen(slackOpen: false, txtOpen: true, tuiOpen: false), "Messages out: it stays closed")
    check(!F.opsPanelMayAutoOpen(slackOpen: false, txtOpen: false, tuiOpen: true), "TUI out: it stays closed")
    check(!F.opsPanelMayAutoOpen(slackOpen: true, txtOpen: false, tuiOpen: true), "two out: it stays closed")
}

func testClaudePathOrder() {
    var asked: [String] = []
    func exe(_ set: Set<String>) -> (String) -> Bool { { p in asked.append(p); return set.contains(p) } }
    let local = "/Users/you/.local/bin/claude"

    check(ClaudeRunner.resolve(configured: "/opt/claude", home: home, isExecutable: exe(["/opt/claude", local]), loginShell: { "/x" }) == "/opt/claude",
          "configured path not first")
    check(ClaudeRunner.resolve(configured: "", home: home, isExecutable: exe([local]), loginShell: { "/x" }) == local, "~/.local/bin second")
    check(ClaudeRunner.resolve(configured: "/missing", home: home, isExecutable: exe(["/usr/local/bin/claude"]),
                               loginShell: { "/usr/local/bin/claude\n" }) == "/usr/local/bin/claude", "login shell last")
    check(ClaudeRunner.resolve(configured: "", home: home, isExecutable: exe([]), loginShell: { nil }) == nil, "nothing found")
    check(ClaudeRunner.resolve(configured: "", home: home, isExecutable: exe([]), loginShell: { "claude not found" }) == nil,
          "shell noise taken for a path")
}
