import Foundation

// Answering Claude Code's permission prompts live. Run with `--input-format stream-json` and
// `--permission-prompt-tool stdio`, `claude -p` writes a `control_request` (subtype `can_use_tool`) to stdout
// whenever a tool needs permission, and waits for a `control_response` on stdin. This is the protocol the
// Claude Agent SDK speaks to the CLI; it isn't a documented CLI contract, so anything unexpected falls back
// to the old path: the CLI denies, and the denial comes back in the result's `permission_denials`.

/// Any JSON value, kept whole so a tool's input can be handed back unchanged when it's allowed.
enum JSONValue: Equatable, Sendable, Decodable {
    case string(String)
    /// Whole numbers stay exact, so an id past 2^53 goes back unchanged.
    case integer(Int64)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? c.decode(Int64.self) {
            self = .integer(i)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    var string: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    /// For JSONSerialization.
    var foundation: Any {
        switch self {
        case .string(let s): return s
        case .integer(let i): return NSNumber(value: i)
        case .number(let n): return NSNumber(value: n)
        case .bool(let b): return b
        case .null: return NSNull()
        case .array(let a): return a.map(\.foundation)
        case .object(let o): return o.mapValues(\.foundation)
        }
    }

    /// The input field that says what a tool wants to touch: a file, a command, a URL. First line only.
    var toolDetail: String? {
        for key in ["file_path", "command", "url", "path", "pattern", "query"] {
            if let v = self[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v.components(separatedBy: .newlines).first
            }
        }
        return nil
    }
}

/// A tool call waiting for a yes or no.
struct PermissionRequest: Equatable, Sendable {
    let requestID: String
    let toolName: String
    let toolUseID: String?
    let detail: String?
    let input: JSONValue

    var label: String { ToolLabel.label(toolName, detail: detail) }

    /// The command, path or URL the tool will touch, whole, without the tool's name in front.
    var commandText: String {
        for key in ["command", "file_path", "notebook_path", "url", "path"] {
            if let v = input[key]?.string, !v.isEmpty { return v }
        }
        return fullDetail
    }

    /// The whole call, for a look before APPROVE: the command, path or URL in full, or else its input as JSON.
    var fullDetail: String {
        for key in ["command", "file_path", "notebook_path", "url", "path"] {
            if let v = input[key]?.string, !v.isEmpty { return "\(toolName): \(v)" }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: input.foundation, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]) else {
            return toolName
        }
        return "\(toolName): \(String(decoding: data, as: UTF8.self))"
    }
}

/// What the runner tells COMMS while a turn runs.
enum PermissionEvent: Equatable, Sendable {
    case asked(PermissionRequest)
    /// Claude Code took the question back (the turn moved on or was cancelled on its side).
    case withdrawn(requestID: String)
}

/// Lines Ready Room writes to `claude`'s stdin, each one JSON object and a newline.
enum ClaudeInput {
    static let denyMessage = "Denied from the COMMS panel. Do not retry it or work around it."

    /// The request, as data in a message, never as an argument.
    static func user(_ text: String) -> Data {
        line(["type": "user", "message": ["role": "user", "content": [["type": "text", "text": text]]],
              "parent_tool_use_id": NSNull()])
    }

    static func allow(_ r: PermissionRequest) -> Data {
        respond(r.requestID, ["behavior": "allow", "updatedInput": r.input.foundation])
    }

    static func deny(_ r: PermissionRequest) -> Data {
        respond(r.requestID, ["behavior": "deny", "message": denyMessage])
    }

    /// For a control request Ready Room doesn't handle, so the CLI isn't left waiting.
    static func unsupported(requestID: String, subtype: String) -> Data {
        line(["type": "control_response",
              "response": ["subtype": "error", "request_id": requestID, "error": "Ready Room doesn't handle \(subtype)"]])
    }

    private static func respond(_ id: String, _ answer: [String: Any]) -> Data {
        line(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": answer]])
    }

    private static func line(_ object: [String: Any]) -> Data {
        // JSONSerialization escapes newlines inside strings, so this is always one line.
        var data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }
}

/// The turn's time limit, which stops running while a question waits for you.
struct TurnDeadline {
    let limit: TimeInterval
    private var used: TimeInterval = 0
    private var runningSince: Date?

    init(limit: TimeInterval, start: Date) {
        self.limit = limit
        runningSince = start
    }

    var isPaused: Bool { runningSince == nil }

    mutating func pause(at now: Date) {
        guard let since = runningSince else { return }
        used += now.timeIntervalSince(since)
        runningSince = nil
    }

    mutating func resume(at now: Date) {
        guard runningSince == nil else { return }
        runningSince = now
    }

    func remaining(at now: Date) -> TimeInterval {
        let running = runningSince.map { now.timeIntervalSince($0) } ?? 0
        return max(0, limit - used - running)
    }
}
