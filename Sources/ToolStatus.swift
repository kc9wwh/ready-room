import Foundation

/// One tool call from her reply: its name and, once the assistant message has it, its input.
struct ToolCall: Equatable, Sendable {
    let name: String
    let input: JSONValue?
}

/// What she's doing while she works, for the COMMS status line: "READING SLACK", "SEARCHING MAIL",
/// "CHECKING CALENDAR", "READING CLAUDE.MD". Built-in tools by name; connector tools by the verb and service in
/// their name, the service guessed from the action when the server is only an id. Uppercase, ending in "…", at
/// most `maxLength` characters.
enum ToolStatus {
    static let maxLength = 40

    /// The first call's line, and how many more there are: "READING NOTES.MD… +2".
    static func line(_ calls: [ToolCall]) -> String? {
        guard let first = calls.first else { return nil }
        let main = line(first.name, input: first.input)
        return calls.count > 1 ? "\(main) +\(calls.count - 1)" : main
    }

    static func line(_ tool: String, input: JSONValue?) -> String {
        let parts = tool.components(separatedBy: "__")
        let text = parts.count >= 3 && parts[0] == "mcp" ? connector(server: parts[1], action: parts.dropFirst(2).joined(separator: "_"))
                                                          : builtIn(tool, input)
        return clip(text.uppercased()) + "…"
    }

    // MARK: Built-in tools

    private static func builtIn(_ tool: String, _ input: JSONValue?) -> String {
        func field(_ key: String) -> String? {
            guard let v = input?[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
            return v.components(separatedBy: .newlines).first
        }
        func file(_ verb: String) -> String {
            guard let path = field("file_path") ?? field("notebook_path") else { return "\(verb) A FILE" }
            return "\(verb) \((path as NSString).lastPathComponent)"
        }
        switch tool {
        case "Read": return file("READING")
        case "Write": return file("WRITING")
        case "Edit", "MultiEdit", "NotebookEdit": return file("EDITING")
        case "Bash": return field("description") ?? "RUNNING A COMMAND"
        case "Grep", "Glob", "LS": return "SEARCHING FILES"
        case "WebSearch": return "SEARCHING THE WEB"
        case "WebFetch":
            guard let host = field("url").flatMap({ URL(string: $0)?.host }), !host.isEmpty else { return "READING THE WEB" }
            return "READING \(host)"
        case "Skill":
            guard let skill = field("skill") else { return "RUNNING A SKILL" }
            let name = skill.components(separatedBy: ":").last ?? skill
            return "RUNNING " + name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        case "Agent", "Task": return "SENDING AN AGENT"
        case "TodoWrite": return "PLANNING"
        case "ToolSearch": return "LOADING TOOLS"
        default: return "USING \(ToolLabel.name(tool))"
        }
    }

    // MARK: Connector tools

    private enum Verb {
        case searching, reading, checking, sending, writing, updating, deleting, running

        init?(_ word: String) {
            switch word {
            case "search", "find", "query", "lookup": self = .searching
            case "read", "get", "fetch", "view", "show", "describe", "download", "open": self = .reading
            case "list", "check", "count": self = .checking
            case "send", "post", "reply", "forward", "share", "schedule": self = .sending
            case "create", "draft", "write", "add", "insert", "upload", "append", "save": self = .writing
            case "update", "edit", "modify", "set", "rename", "move", "mark", "label", "respond": self = .updating
            case "delete", "remove", "trash", "clear": self = .deleting
            case "run", "execute", "invoke", "start", "prepare": self = .running
            default: return nil
            }
        }

        /// The line for this verb on a service ("SENDING VIA SLACK") or on what the action names ("SENDING MESSAGE").
        func line(service: String?, rest: String) -> String {
            switch self {
            case .searching: return join("SEARCHING", service ?? rest)
            case .reading: return join("READING", service ?? rest)
            case .checking: return join("CHECKING", service ?? rest)
            case .sending: return service.map { "SENDING VIA \($0)" } ?? join("SENDING", rest)
            case .writing: return service.map { "WRITING IN \($0)" } ?? join("WRITING", rest)
            case .updating: return join("UPDATING", service ?? rest)
            case .deleting: return service.map { "DELETING FROM \($0)" } ?? join("DELETING", rest)
            case .running: return join("RUNNING", rest.isEmpty ? (service ?? "") : rest)
            }
        }

        private func join(_ verb: String, _ object: String) -> String {
            object.isEmpty ? verb : "\(verb) \(object)"
        }
    }

    /// Services a connector's own name might give, as the panel says them.
    private static let services: [String: String] = [
        "slack": "SLACK", "gmail": "MAIL", "mail": "MAIL", "calendar": "CALENDAR", "gcal": "CALENDAR",
        "drive": "DRIVE", "gdrive": "DRIVE", "github": "GITHUB", "notion": "NOTION", "linear": "LINEAR",
        "jira": "JIRA", "confluence": "CONFLUENCE", "asana": "ASANA", "figma": "FIGMA",
    ]

    /// Words in an action that only one service uses, for a server named by an id.
    private static let serviceNouns: [String: String] = [
        "thread": "MAIL", "threads": "MAIL", "draft": "MAIL", "drafts": "MAIL",
        "event": "CALENDAR", "events": "CALENDAR", "calendars": "CALENDAR",
    ]

    private static func connector(server rawServer: String, action: String) -> String {
        var words = action.lowercased().split(separator: "_").map(String.init).filter { !$0.isEmpty }
        var service = serviceName(rawServer)
        // "slack_send_message": the action may lead with its service, named or not by the server.
        if let first = words.first, let named = services[first], service == nil || service == named {
            service = named
            words.removeFirst()
        }
        guard let v = words.firstIndex(where: { Verb($0) != nil }), let verb = Verb(words[v]) else {
            return "USING \(service ?? ToolLabel.name(action))"
        }
        words.remove(at: v)
        if service == nil { service = words.lazy.compactMap { serviceNouns[$0] }.first }
        return verb.line(service: service, rest: words.joined(separator: " ").uppercased())
    }

    /// The server's name as a service, or nil when it's an id that says nothing.
    private static func serviceName(_ server: String) -> String? {
        var s = server
        if s.hasPrefix("claude_ai_") { s = String(s.dropFirst("claude_ai_".count)) }
        if s.hasPrefix("plugin_") { s = s.components(separatedBy: "_").last ?? s }
        if s.count >= 32 && s.allSatisfy({ $0.isHexDigit || $0 == "-" }) { return nil }
        let words = s.lowercased().split(separator: "_").map(String.init)
        // "Google_Calendar" is the calendar.
        if let known = words.reversed().lazy.compactMap({ services[$0] }).first { return known }
        return words.joined(separator: " ").uppercased()
    }

    // MARK: Length

    /// Short enough to take the "…": cut at a word if one ends past halfway, otherwise mid-word (a long file name).
    private static func clip(_ text: String) -> String {
        let room = maxLength - 1
        guard text.count > room else { return text }
        let cut = text.prefix(room)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > room / 2 {
            return String(cut[..<space])
        }
        return String(cut)
    }
}
