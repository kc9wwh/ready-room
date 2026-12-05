import Foundation

let claudeControlTests: [(String, () throws -> Void)] = [
    ("testDecodesApprovalRequest", testDecodesApprovalRequest),
    ("testDecodesPanelDenial", testDecodesPanelDenial),
    ("testControlMessagesWithoutAHandler", testControlMessagesWithoutAHandler),
    ("testEncodesUserMessage", testEncodesUserMessage),
    ("testEncodesAllowAndDeny", testEncodesAllowAndDeny),
    ("testEncodesUnsupportedRequest", testEncodesUnsupportedRequest),
    ("testJSONValueRoundTrip", testJSONValueRoundTrip),
    ("testTurnDeadlinePauses", testTurnDeadlinePauses),
    ("testStaleResumeNeedsTheMessage", testStaleResumeNeedsTheMessage),
]

// Fixtures recorded from real `claude -p --input-format stream-json --output-format stream-json --verbose
// --permission-prompt-tool stdio` runs, answered allow (claude-approve) and deny (claude-approve-denied).

func permissionRequests(_ events: [ClaudeEvent]) -> [PermissionRequest] {
    events.compactMap { if case .permissionRequest(let r) = $0 { return r }; return nil }
}

func testDecodesApprovalRequest() throws {
    let events = try fixtureEvents("claude-approve")
    let asks = permissionRequests(events)
    check(asks.count == 1, "requests \(asks.count)")
    guard let r = asks.first else { return }
    check(r.requestID == "a68d1801-df2c-4f46-89fa-bcfd8779cf51", "request id \(r.requestID)")
    check(r.toolName == "Write" && r.toolUseID == "toolu_013otpQKgULF7JdMYQrm7kQa", "tool \(r.toolName) \(String(describing: r.toolUseID))")
    check(r.detail == "/tmp/probe.txt", "detail \(String(describing: r.detail))")
    check(r.label == "WRITE · /tmp/probe.txt", "label \(r.label)")
    check(r.input == .object(["file_path": .string("/tmp/probe.txt"), "content": .string("hello")]), "input \(r.input)")
    guard case .result(let res)? = events.last(where: { if case .result = $0 { return true }; return false }) else {
        return check(false, "no result")
    }
    check(!res.isError && res.denials.isEmpty, "allowed turn: \(res)")
}

func testDecodesPanelDenial() throws {
    let events = try fixtureEvents("claude-approve-denied")
    guard let ask = permissionRequests(events).first,
          case .result(let res)? = events.last(where: { if case .result = $0 { return true }; return false }) else {
        return check(false, "no request or result")
    }
    // A denial from the panel comes back in permission_denials too, under the same tool use.
    check(res.denials.map(\.toolUseID) == [ask.toolUseID ?? "?"], "denials \(res.denials)")
}

func testControlMessagesWithoutAHandler() {
    func ev(_ s: String) -> ClaudeEvent? { ClaudeEvent.decode(Data(s.utf8)) }
    check(ev(#"{"type":"control_cancel_request","request_id":"r1"}"#) == .controlCancel(requestID: "r1"), "cancel")
    check(ev(#"{"type":"control_request","request_id":"r2","request":{"subtype":"hook_callback","callback_id":"x"}}"#)
          == .controlRequest(requestID: "r2", subtype: "hook_callback"), "unknown subtype needs an answer")
    check(ev(#"{"type":"control_request","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{}}}"#) == .other,
          "no request id: nothing to answer")
    let bash = ev(#"{"type":"control_request","request_id":"r3","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"gh pr list\n--state open","timeout":120000}}}"#)
    guard case .permissionRequest(let r)? = bash else { return check(false, "bash request: \(String(describing: bash))") }
    check(r.detail == "gh pr list" && r.toolUseID == nil, "first line of the command: \(String(describing: r.detail))")
}

func object(_ data: Data) -> [String: Any]? {
    try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

func testEncodesUserMessage() {
    let said = "--dangerously-skip-permissions\nwhat's next?"
    let line = ClaudeInput.user(said)
    check(line.last == 0x0A && line.filter { $0 == 0x0A }.count == 1, "one newline-terminated line")
    guard let o = object(line), let msg = o["message"] as? [String: Any],
          let content = msg["content"] as? [[String: Any]] else { return check(false, "shape \(String(decoding: line, as: UTF8.self))") }
    check(o["type"] as? String == "user" && msg["role"] as? String == "user", "user message")
    check(content.first?["type"] as? String == "text" && content.first?["text"] as? String == said, "text kept as data: \(content)")
    check(o["parent_tool_use_id"] is NSNull, "parent_tool_use_id null")
}

func testEncodesAllowAndDeny() {
    let r = PermissionRequest(requestID: "r1", toolName: "Write", toolUseID: "t1", detail: "/tmp/probe.txt",
                              input: .object(["file_path": .string("/tmp/probe.txt"), "content": .string("hello"), "n": .number(3)]))
    for (line, allow) in [(ClaudeInput.allow(r), true), (ClaudeInput.deny(r), false)] {
        check(line.last == 0x0A && line.filter { $0 == 0x0A }.count == 1, "one line")
        guard let o = object(line), let resp = o["response"] as? [String: Any], let answer = resp["response"] as? [String: Any] else {
            check(false, "shape \(String(decoding: line, as: UTF8.self))"); continue
        }
        check(o["type"] as? String == "control_response", "type")
        check(resp["subtype"] as? String == "success" && resp["request_id"] as? String == "r1", "envelope \(resp)")
        if allow {
            check(answer["behavior"] as? String == "allow", "allow \(answer)")
            let input = answer["updatedInput"] as? [String: Any]
            check(input?["file_path"] as? String == "/tmp/probe.txt" && input?["content"] as? String == "hello"
                  && (input?["n"] as? NSNumber)?.intValue == 3, "input echoed: \(String(describing: input))")
        } else {
            check(answer["behavior"] as? String == "deny" && answer["message"] as? String == ClaudeInput.denyMessage, "deny \(answer)")
        }
    }
}

func testEncodesUnsupportedRequest() {
    let line = ClaudeInput.unsupported(requestID: "r9", subtype: "hook_callback")
    guard let o = object(line), let resp = o["response"] as? [String: Any] else { return check(false, "shape") }
    check(o["type"] as? String == "control_response" && resp["subtype"] as? String == "error"
          && resp["request_id"] as? String == "r9" && (resp["error"] as? String)?.contains("hook_callback") == true, "error reply \(resp)")
}

func testJSONValueRoundTrip() throws {
    let text = #"{"a":[1,2.5,true,null,"x"],"b":{"c":"d"},"e":false}"#
    let v = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    check(v == .object(["a": .array([.integer(1), .number(2.5), .bool(true), .null, .string("x")]),
                        "b": .object(["c": .string("d")]), "e": .bool(false)]), "decoded \(v)")
    let back = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: v.foundation)) as? [String: Any]
    check((back?["a"] as? [Any])?.count == 5 && (back?["e"] as? Bool) == false, "foundation round trip \(String(describing: back))")
    check(v["b"]?["c"]?.string == "d" && v["a"]?.string == nil, "subscripts")
    // An id past 2^53 goes back exactly as it came, or approving would change the tool call.
    let big = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"id":9007199254740993,"x":-12,"y":1e3}"#.utf8))
    let echoed = String(decoding: try JSONSerialization.data(withJSONObject: big.foundation), as: UTF8.self)
    check(echoed.contains("9007199254740993") && echoed.contains("-12"), "integers changed: \(echoed)")
}

func testTurnDeadlinePauses() {
    let t0 = at(2026, 12, 4, 14)
    var d = TurnDeadline(limit: 300, start: t0)
    check(d.remaining(at: t0.addingTimeInterval(100)) == 200, "running")
    d.pause(at: t0.addingTimeInterval(100))
    d.pause(at: t0.addingTimeInterval(150))
    check(d.isPaused && d.remaining(at: t0.addingTimeInterval(1000)) == 200, "paused keeps what's left")
    d.resume(at: t0.addingTimeInterval(1000))
    d.resume(at: t0.addingTimeInterval(1010))
    check(!d.isPaused && d.remaining(at: t0.addingTimeInterval(1150)) == 50, "resumed: \(d.remaining(at: t0.addingTimeInterval(1150)))")
    check(d.remaining(at: t0.addingTimeInterval(5000)) == 0, "never negative")
}

func testStaleResumeNeedsTheMessage() throws {
    let events = try fixtureEvents("claude-bad-resume")
    guard case .result(let r)? = events.last(where: { if case .result = $0 { return true }; return false }) else {
        return check(false, "no result")
    }
    check(r.errors.first?.hasPrefix("No conversation found") == true, "errors \(r.errors)")
    check(ClaudeTurn(sessionID: nil, result: r, streamedText: "", stderr: "").isStaleResume, "stale from the result")
    check(ClaudeTurn(sessionID: nil, result: nil, streamedText: "", stderr: "No conversation found with session ID: x\n").isStaleResume,
          "stale from stderr")
    // Any other error before the first turn (auth, quota) keeps the conversation.
    let other = ClaudeResult(text: "", isError: true, subtype: "error_during_execution", turns: 0, durationMS: 0, denials: [],
                             sessionID: "s", errors: ["Invalid API key"])
    check(!ClaudeTurn(sessionID: "s", result: other, streamedText: "", stderr: "").isStaleResume, "other 0-turn error read as stale")
}
