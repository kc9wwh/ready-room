import Foundation

// Reading `claude -p --output-format stream-json --verbose --include-partial-messages`: one JSON object per
// line. Only a few event kinds matter to COMMS; everything else, including kinds a newer Claude Code adds,
// decodes as `.other` and is skipped. Permission prompts arrive as control requests (ClaudeControl.swift).

/// A tool call Claude Code refused because the working folder's settings don't allow it.
struct PermissionDenial: Equatable, Sendable {
    let toolName: String
    let toolUseID: String
    /// What it wanted to touch (a file, a command, a URL), when the input says.
    let detail: String?

    /// "WRITE · /tmp/probe.txt", "SLACK SEND MESSAGE".
    var label: String { ToolLabel.label(toolName, detail: detail) }
}

/// The `result` event that ends a turn.
struct ClaudeResult: Equatable, Sendable {
    let text: String
    let isError: Bool
    let subtype: String
    let turns: Int
    let durationMS: Int?
    let denials: [PermissionDenial]
    let sessionID: String?
    /// What went wrong, for an error result ("No conversation found with session ID: …").
    var errors: [String] = []
}

enum ClaudeEvent: Equatable, Sendable, Decodable {
    /// The `system` / `init` event, with the conversation's id.
    case started(sessionID: String)
    /// A piece of her reply as it streams.
    case textDelta(String)
    /// An assistant message calling tools, with their inputs.
    case toolUse([ToolCall])
    /// An assistant message with her finished text: the block's deltas are all in, ahead of the result.
    case textDone
    case result(ClaudeResult)
    /// A tool needs a yes or no (`control_request` / `can_use_tool`).
    case permissionRequest(PermissionRequest)
    /// Another kind of control request, which still needs an answer so the CLI isn't left waiting.
    case controlRequest(requestID: String, subtype: String)
    /// The CLI withdrew a control request it sent.
    case controlCancel(requestID: String)
    case other

    /// One line of output; nil for a blank or unparseable line.
    static func decode(_ line: Data) -> ClaudeEvent? {
        guard !line.isEmpty else { return nil }
        return try? JSONDecoder().decode(ClaudeEvent.self, from: line)
    }

    init(from decoder: Decoder) throws {
        let raw = try Raw(from: decoder)
        switch raw.type {
        case "system" where raw.subtype == "init":
            self = raw.session_id.map { .started(sessionID: $0) } ?? .other
        case "stream_event" where raw.parent_tool_use_id == nil:
            if raw.event?.type == "content_block_delta", raw.event?.delta?.type == "text_delta", let text = raw.event?.delta?.text {
                self = .textDelta(text)
            } else {
                self = .other
            }
        case "assistant" where raw.parent_tool_use_id == nil:
            let tools = (raw.message?.content ?? []).filter { $0.type == "tool_use" }
                .compactMap { block in block.name.map { ToolCall(name: $0, input: block.input) } }
            if !tools.isEmpty {
                self = .toolUse(tools)
            } else {
                self = (raw.message?.content ?? []).contains { $0.type == "text" } ? .textDone : .other
            }
        case "result":
            self = .result(ClaudeResult(
                text: raw.result ?? "",
                isError: raw.is_error ?? false,
                subtype: raw.subtype ?? "",
                turns: raw.num_turns ?? 0,
                durationMS: raw.duration_ms,
                denials: (raw.permission_denials ?? []).map {
                    PermissionDenial(toolName: $0.tool_name ?? "TOOL", toolUseID: $0.tool_use_id ?? "", detail: $0.tool_input?.toolDetail)
                },
                sessionID: raw.session_id,
                errors: raw.errors ?? []))
        case "control_request":
            guard let id = raw.request_id, let req = raw.request else { self = .other; return }
            if req.subtype == "can_use_tool", let tool = req.tool_name {
                let input = req.input ?? .object([:])
                self = .permissionRequest(PermissionRequest(requestID: id, toolName: tool, toolUseID: req.tool_use_id,
                                                            detail: input.toolDetail, input: input))
            } else {
                self = .controlRequest(requestID: id, subtype: req.subtype ?? "unknown")
            }
        case "control_cancel_request":
            self = raw.request_id.map { .controlCancel(requestID: $0) } ?? .other
        default:
            self = .other
        }
    }

    // The fields read, all optional so a missing one never fails the line.
    private struct Raw: Decodable {
        let type: String?
        let subtype: String?
        let session_id: String?
        let parent_tool_use_id: String?
        let event: StreamEvent?
        let message: Message?
        let result: String?
        let is_error: Bool?
        let num_turns: Int?
        let duration_ms: Int?
        let permission_denials: [Denial]?
        let errors: [String]?
        let request_id: String?
        let request: ControlRequest?
    }

    private struct ControlRequest: Decodable {
        let subtype: String?
        let tool_name: String?
        let tool_use_id: String?
        let input: JSONValue?
    }

    private struct StreamEvent: Decodable {
        let type: String?
        let delta: Delta?
    }

    private struct Delta: Decodable {
        let type: String?
        let text: String?
    }

    private struct Message: Decodable {
        let content: [Block]?
    }

    private struct Block: Decodable {
        let type: String?
        let name: String?
        let input: JSONValue?
    }

    private struct Denial: Decodable {
        let tool_name: String?
        let tool_use_id: String?
        let tool_input: JSONValue?
    }
}

/// What a turn shows while it runs, before its result: her reply's text as it streams, and each tool call.
enum TurnProgress: Equatable, Sendable {
    /// The run's Claude Code session, from its first event, so it can be resumed even if the run never finishes.
    case session(String)
    /// A piece of her reply. One that follows a tool call starts with a blank line, so her text blocks don't run
    /// together.
    case text(String)
    case tools([ToolCall])
    /// A text block is complete, so its last sentence can be spoken before the result arrives.
    case textDone
}

/// Splits a byte stream into lines, holding back a line until its newline arrives.
struct LineBuffer {
    private var pending = Data()

    mutating func append(_ chunk: Data) -> [Data] {
        pending.append(chunk)
        var lines: [Data] = []
        while let nl = pending.firstIndex(of: 0x0A) {
            let line = trimCR(pending[pending.startIndex..<nl])
            pending = Data(pending[pending.index(after: nl)...])
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }

    /// Whatever is left once the stream ends.
    mutating func finish() -> [Data] {
        let tail = trimCR(pending)
        pending = Data()
        return tail.isEmpty ? [] : [tail]
    }

    private func trimCR(_ d: Data) -> Data {
        d.last == 0x0D ? Data(d.dropLast()) : Data(d)
    }
}

/// Readable names for tools: "Write" → "WRITE", "mcp__<connector id>__slack_send_message" → "SLACK SEND MESSAGE",
/// "mcp__fleet__get_hosts" → "FLEET · GET HOSTS".
enum ToolLabel {
    /// "WRITE · /tmp/probe.txt": the name, then what it touches, kept short.
    static func label(_ tool: String, detail: String?) -> String {
        let name = name(tool)
        guard let detail, !detail.isEmpty else { return name }
        let room = max(8, 64 - name.count)
        let short = detail.count > room ? String(detail.prefix(room - 1)) + "…" : detail
        return "\(name) · \(short)"
    }

    static func name(_ tool: String) -> String {
        let parts = tool.components(separatedBy: "__")
        guard parts.count >= 3, parts[0] == "mcp" else { return words(tool) }
        let action = parts.dropFirst(2).joined(separator: " ").replacingOccurrences(of: "_", with: " ").uppercased()
        var server = parts[1]
        if server.hasPrefix("claude_ai_") { server = String(server.dropFirst("claude_ai_".count)) }
        if server.hasPrefix("plugin_") { server = server.components(separatedBy: "_").last ?? server }
        // claude.ai connectors are named by an id, which says nothing.
        if isID(server) { return action }
        let label = server.replacingOccurrences(of: "_", with: " ").uppercased()
        return action.hasPrefix(label) ? action : "\(label) · \(action)"
    }

    /// "WebFetch" → "WEB FETCH".
    private static func words(_ s: String) -> String {
        var out = ""
        for (i, ch) in s.enumerated() {
            if i > 0, ch.isUppercase, let prev = out.last, prev.isLowercase { out.append(" ") }
            out.append(ch == "_" ? " " : ch)
        }
        return out.uppercased()
    }

    private static func isID(_ s: String) -> Bool {
        s.count >= 32 && s.allSatisfy { $0.isHexDigit || $0 == "-" }
    }
}
