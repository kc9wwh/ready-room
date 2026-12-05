import Foundation

let claudeStreamTests: [(String, () throws -> Void)] = [
    ("testDecodesPlainTurn", testDecodesPlainTurn),
    ("testDecodesDeniedTool", testDecodesDeniedTool),
    ("testDecodesStaleResume", testDecodesStaleResume),
    ("testUnknownEventsAreOther", testUnknownEventsAreOther),
    ("testLineBufferJoinsSplitLines", testLineBufferJoinsSplitLines),
    ("testToolLabels", testToolLabels),
]

/// Lines of a fixture recorded from a real `claude -p --output-format stream-json --verbose
/// --include-partial-messages` run, trimmed of the recorder's tool list, hook output and paths.
func fixtureEvents(_ name: String) throws -> [ClaudeEvent] {
    let data = try Data(contentsOf: URL(fileURLWithPath: "tests/fixtures/\(name).jsonl"))
    var buffer = LineBuffer()
    let lines = buffer.append(data) + buffer.finish()
    return lines.compactMap(ClaudeEvent.decode)
}

func testDecodesPlainTurn() throws {
    let events = try fixtureEvents("claude-hello")
    check(events.first { if case .started = $0 { return true }; return false } == .started(sessionID: "c4703acd-aba4-4878-9e7c-cc75d06e8349"),
          "no init event with the session id")
    let text = events.compactMap { if case .textDelta(let t) = $0 { return t }; return nil }.joined()
    check(text == "Hello, Josh. Good to hear you, what are we working on?", "deltas joined to \(text.debugDescription)")
    guard case .result(let r)? = events.last(where: { if case .result = $0 { return true }; return false }) else {
        return check(false, "no result event")
    }
    check(r.text == "Hello, Josh. Good to hear you, what are we working on?", "result text \(r.text)")
    check(!r.isError && r.subtype == "success" && r.turns == 1, "result flags \(r)")
    check(r.denials.isEmpty, "denials in a plain turn")
    check(r.sessionID == "c4703acd-aba4-4878-9e7c-cc75d06e8349", "result session id \(String(describing: r.sessionID))")
    check(r.durationMS == 2114, "duration \(String(describing: r.durationMS))")
}

func testDecodesDeniedTool() throws {
    let events = try fixtureEvents("claude-denied")
    let tools = events.flatMap { if case .toolUse(let calls) = $0 { return calls }; return [] }
    check(tools.map(\.name) == ["Write"], "tool uses \(tools)")
    // The input comes with it, for the status line.
    check(tools.first?.input?["file_path"]?.string == "/tmp/probe.txt", "tool input \(String(describing: tools.first?.input))")
    guard case .result(let r)? = events.last(where: { if case .result = $0 { return true }; return false }) else {
        return check(false, "no result event")
    }
    check(!r.isError, "a denial isn't an error")
    check(r.denials == [PermissionDenial(toolName: "Write", toolUseID: "toolu_01GWLF9gdYLyRWzgZvpSNdVS", detail: "/tmp/probe.txt")],
          "denials \(r.denials)")
    check(r.denials.first?.label == "WRITE · /tmp/probe.txt", "label \(r.denials.first?.label ?? "")")
    check(r.text.hasPrefix("The write didn't go through"), "result text \(r.text)")
    // The finished text block is announced before the result; thinking blocks aren't.
    let done = events.filter { $0 == .textDone }.count
    check(done == 1, "text blocks done \(done)")
    // Thinking deltas are not part of the spoken reply.
    let text = events.compactMap { if case .textDelta(let t) = $0 { return t }; return nil }.joined()
    check(text == r.text, "deltas \(text.debugDescription) differ from the result")
}

func testDecodesStaleResume() throws {
    let events = try fixtureEvents("claude-bad-resume")
    guard events.count == 1, case .result(let r) = events[0] else { return check(false, "events \(events)") }
    check(r.isError && r.turns == 0 && r.subtype == "error_during_execution", "stale resume \(r)")
    check(r.text.isEmpty, "stale resume has no text, got \(r.text)")
}

func testUnknownEventsAreOther() {
    let lines = [
        #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed"}}"#,
        #"{"type":"system","subtype":"hook_started","hook_name":"SessionStart:startup"}"#,
        #"{"type":"something_new","payload":[1,2,3]}"#,
        #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}}"#,
        // A subagent's text (parent_tool_use_id set) is not her reply.
        #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"sub"}},"parent_tool_use_id":"toolu_1"}"#,
        #"{"type":"assistant","message":{"content":[{"type":"text","text":"sub"}]},"parent_tool_use_id":"toolu_1"}"#,
        #"{"type":"assistant","message":{"content":[{"type":"thinking","thinking":"hm"}]}}"#,
    ]
    for line in lines {
        let e = ClaudeEvent.decode(Data(line.utf8))
        check(e == .other, "\(line) decoded as \(String(describing: e))")
    }
    // Her own finished text block.
    let done = ClaudeEvent.decode(Data(#"{"type":"assistant","message":{"content":[{"type":"text","text":"hi"}]}}"#.utf8))
    check(done == .textDone, "text block decoded as \(String(describing: done))")
    check(ClaudeEvent.decode(Data("not json".utf8)) == nil, "garbage decoded")
    check(ClaudeEvent.decode(Data()) == nil, "empty line decoded")
}

func testLineBufferJoinsSplitLines() {
    var b = LineBuffer()
    check(b.append(Data("{\"a\":".utf8)).isEmpty, "half a line came out")
    let first = b.append(Data("1}\n{\"b\":2}\n{\"c\"".utf8))
    check(first.map { String(decoding: $0, as: UTF8.self) } == ["{\"a\":1}", "{\"b\":2}"], "lines \(first)")
    check(b.append(Data("\r\n\n".utf8)).map { String(decoding: $0, as: UTF8.self) } == ["{\"c\""], "CRLF line not trimmed")
    check(b.append(Data(":3}".utf8)).isEmpty, "unterminated tail came out early")
    check(b.finish().map { String(decoding: $0, as: UTF8.self) } == [":3}"], "tail not flushed at the end")
    check(b.finish().isEmpty, "finish twice repeated the tail")
}

func testToolLabels() {
    check(ToolLabel.name("Write") == "WRITE", "Write")
    check(ToolLabel.name("WebFetch") == "WEB FETCH", "WebFetch: \(ToolLabel.name("WebFetch"))")
    check(ToolLabel.name("mcp__5fcb4fbd-7fec-4c08-a148-ee709caf9134__slack_send_message") == "SLACK SEND MESSAGE",
          "connector: \(ToolLabel.name("mcp__5fcb4fbd-7fec-4c08-a148-ee709caf9134__slack_send_message"))")
    check(ToolLabel.name("mcp__fleet__get_hosts") == "FLEET · GET HOSTS", "named server: \(ToolLabel.name("mcp__fleet__get_hosts"))")
    check(ToolLabel.name("mcp__claude_ai_Slack__slack_search") == "SLACK SEARCH", "claude.ai server: \(ToolLabel.name("mcp__claude_ai_Slack__slack_search"))")
    check(ToolLabel.name("mcp__plugin_voicemode_voicemode__converse") == "VOICEMODE · CONVERSE",
          "plugin server: \(ToolLabel.name("mcp__plugin_voicemode_voicemode__converse"))")

    let bash = PermissionDenial(toolName: "Bash", toolUseID: "t", detail: String(repeating: "x", count: 100))
    check(bash.label.count <= 70 && bash.label.hasPrefix("BASH · ") && bash.label.hasSuffix("…"), "long detail not cut: \(bash.label)")
    check(PermissionDenial(toolName: "mcp__fleet__run_live_query", toolUseID: "t", detail: nil).label == "FLEET · RUN LIVE QUERY", "no detail")
}
