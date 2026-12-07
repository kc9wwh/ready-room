import Foundation

/// The tools Ready Room's MCP server offers: Dax's four for sending and checking away missions (server `ready-room`),
/// and the missions' `issue_link` and `issue_template` (server `ready-room-mission`). Handlers answer in JSON text, or a plain sentence
/// when something's wrong.
enum MissionTools {
    static let titleLimit = 40
    /// The MCP server names, so Claude Code calls the tools `mcp__ready-room__start_mission` and
    /// `mcp__ready-room-mission__issue_link`.
    static let daxServer = "ready-room"
    static let missionServer = "ready-room-mission"

    static let dax: [MCPTool] = [
        MCPTool(name: "start_mission",
                description: "Send a new away mission: a background Claude Code run that works on its own and shows as a card in Ready Room. Returns id, status and leader (the away team leader's name). Use it for anything that takes more than about a minute. A job that already has a mission gets message_mission instead.",
                schema: schema(["title": "Card title, \(titleLimit) characters at most",
                                "description": "One line for the card: what it's for",
                                "brief": "Everything the away team needs: the customer, which call or thread, and what to produce. Not where to save: the team writes its own md brief."],
                               required: ["title", "description", "brief"])),
        MCPTool(name: "list_missions",
                description: "List the away mission cards: status, what each is doing, and finished results.",
                schema: schema([:], required: [])),
        MCPTool(name: "message_mission",
                description: "Tell an away mission something: new instructions, a correction, or how to redo its work. A finished one runs again with the message; a running one gets it when its current run ends.",
                schema: schema(["id": "The mission's id, like M3", "message": "What to tell it"], required: ["id", "message"])),
        MCPTool(name: "cancel_mission",
                description: "Stop an away mission that's queued or running.",
                schema: schema(["id": "The mission's id, like M3"], required: ["id"])),
    ]

    static let mission: [MCPTool] = [
        MCPTool(name: "issue_link",
                description: "Build a pre-filled GitHub create-issue link for Josh to review and submit. A body too long for a link is saved to its own issue-body-<title>.md in your folder.",
                schema: schema(["repo": "owner/name, like fleetdm/fleet", "title": "Issue title", "body": "Issue body, in Markdown"],
                               arrays: ["labels": "Label names"], required: ["repo", "title", "body", "labels"])),
        MCPTool(name: "issue_template",
                description: "Get a GitHub repo's current issue template, exactly as written, from its .github/ISSUE_TEMPLATE folder. Use it before drafting an issue and follow it over any template a skill carries. Its front matter has the title and labels to pass to issue_link.",
                schema: schema(["repo": "owner/name, like fleetdm/fleet", "name": "The template's file name, like feature-request or bug-report"],
                               required: ["repo", "name"])),
    ]

    // MARK: Dax's tools

    @MainActor
    static func callDax(_ name: String, _ args: [String: Any], control: MissionControl, now: Date = Date()) -> (text: String, isError: Bool) {
        switch name {
        case "start_mission":
            let fields = strings(args, ["title", "description", "brief"])
            guard fields.missing.isEmpty else { return missing(fields.missing) }
            let title = String(fields.values["title"]!.prefix(titleLimit)).trimmingCharacters(in: .whitespaces)
            switch control.start(title: title, description: fields.values["description"]!, brief: fields.values["brief"]!) {
            case .running(let id):
                var out: [String: Any] = ["id": id, "status": "running"]
                if let leader = control.missions.first(where: { $0.id == id })?.leader?.name { out["leader"] = leader }
                return (json(out), false)
            case .queued(let id, let ahead):
                var out: [String: Any] = ["id": id, "status": "queued", "ahead": ahead]
                if let leader = control.missions.first(where: { $0.id == id })?.leader?.name { out["leader"] = leader }
                return (json(out), false)
            case .failed(let id, let reason): return ("\(id) couldn't start. \(reason)", true)
            }
        case "list_missions":
            return (json(control.missions.map { listing($0, control: control, now: now) }), false)
        case "message_mission":
            let fields = strings(args, ["id", "message"])
            guard fields.missing.isEmpty else { return missing(fields.missing) }
            let id = fields.values["id"]!.uppercased()
            switch control.message(id: id, text: fields.values["message"]!) {
            case .sent: return (json(["id": id, "status": "sent"]), false)
            case .held: return (json(["id": id, "status": "held until its current run ends"]), false)
            case .unknown: return (noMission(id, control), true)
            }
        case "cancel_mission":
            let fields = strings(args, ["id"])
            guard fields.missing.isEmpty else { return missing(fields.missing) }
            let id = fields.values["id"]!.uppercased()
            guard control.missions.contains(where: { $0.id == id }) else { return (noMission(id, control), true) }
            return control.cancel(id: id) ? (json(["id": id, "status": "cancelled"]), false) : ("\(id) has already finished.", true)
        default:
            return ("Unknown tool \(name).", true)
        }
    }

    @MainActor
    private static func listing(_ m: AwayMission, control: MissionControl, now: Date) -> [String: Any] {
        var out: [String: Any] = ["id": m.id, "title": m.title, "description": m.description, "status": m.status.code,
                                  "minutes": max(0, Int((m.finished ?? now).timeIntervalSince(m.started) / 60))]
        if let leader = m.leader { out["leader"] = leader.name }
        if let doing = control.activity[m.id] { out["activity"] = doing }
        if let asking = control.questions[m.id]?.first {
            out["waitingOn"] = asking.label
            out["waitingDetail"] = asking.fullDetail
        }
        if let r = m.result {
            out["summary"] = r.summary
            out["links"] = r.links.map { ["label": $0.label, "target": $0.target] }
            out["assumptions"] = r.assumptions
        }
        if let e = m.error { out["error"] = e }
        return out
    }

    @MainActor
    private static func noMission(_ id: String, _ control: MissionControl) -> String {
        let ids = control.missions.map(\.id)
        return ids.isEmpty ? "No mission \(id). There are none." : "No mission \(id). Current: \(ids.joined(separator: ", "))."
    }

    // MARK: The missions' tool

    /// `folder` is the calling mission's, from its run's token.
    static func callMission(_ name: String, _ args: [String: Any], folder: String,
                            fetch: @escaping IssueTemplate.Fetch) async -> (text: String, isError: Bool) {
        switch name {
        case "issue_link": return issueLink(args, folder: folder)
        case "issue_template": return await IssueTemplate.answer(args, fetch: fetch)
        default: return ("Unknown tool \(name).", true)
        }
    }

    private static func issueLink(_ args: [String: Any], folder: String) -> (text: String, isError: Bool) {
        let fields = strings(args, ["repo", "title", "body"])
        guard fields.missing.isEmpty else { return missing(fields.missing) }
        guard let labels = args["labels"] as? [Any], labels.allSatisfy({ $0 is String }) else { return missing(["labels"]) }
        let repo = fields.values["repo"]!
        guard repo.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil else {
            return ("repo must be owner/name, like fleetdm/fleet.", true)
        }
        let link = IssueLink.make(repo: repo, title: fields.values["title"]!, body: fields.values["body"]!,
                                  labels: labels.compactMap { $0 as? String }, folder: folder)
        var out: [String: Any] = ["url": link.url]
        if let file = link.bodyFile {
            out["bodyFile"] = file
            out["note"] = "The body was too long for a link. It's saved in bodyFile; Josh pastes it in after opening the link."
        }
        return (json(out), false)
    }

    // MARK: Helpers

    private static func schema(_ strings: [String: String], arrays: [String: String] = [:], required: [String]) -> [String: Any] {
        var properties: [String: Any] = strings.mapValues { ["type": "string", "description": $0] }
        for (key, about) in arrays { properties[key] = ["type": "array", "items": ["type": "string"], "description": about] }
        return ["type": "object", "properties": properties, "required": required]
    }

    /// The named arguments as non-empty strings, and which ones are missing.
    private static func strings(_ args: [String: Any], _ keys: [String]) -> (values: [String: String], missing: [String]) {
        var values: [String: String] = [:]
        var missing: [String] = []
        for key in keys {
            if let v = args[key] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                values[key] = v
            } else {
                missing.append(key)
            }
        }
        return (values, missing)
    }

    private static func missing(_ keys: [String]) -> (text: String, isError: Bool) {
        ("Missing \(keys.joined(separator: ", ")).", true)
    }

    private static func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// A pre-filled GitHub create-issue link.
enum IssueLink {
    /// Longer links get cut off by browsers or refused by GitHub, so the body moves to a file.
    static let maxURL = 8000

    static func make(repo: String, title: String, body: String, labels: [String], folder: String) -> (url: String, bodyFile: String?) {
        let base = "https://github.com/\(repo)/issues/new?title=\(encode(title))"
            + (labels.isEmpty ? "" : "&labels=\(encode(labels.joined(separator: ",")))")
        let full = base + "&body=\(encode(body))"
        guard full.count > maxURL else { return (full, nil) }
        let file = bodyFile(title: title, folder: folder)
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try body.write(toFile: file, atomically: true, encoding: .utf8)
            return (base, file)
        } catch {
            // Without the file the body would be lost, so the long link it is.
            NSLog("Ready Room: couldn't save %@: %@", file, error.localizedDescription)
            return (full, nil)
        }
    }

    /// `issue-body-<title>.md`, with -2, -3… when that name is taken, so one mission's several issues keep their bodies.
    private static func bodyFile(title: String, folder: String) -> String {
        let slug = MissionFolder.slug(title)
        let base = "\(folder)/issue-body" + (slug.isEmpty ? "" : "-\(slug)")
        var file = base + ".md"
        var n = 2
        while FileManager.default.fileExists(atPath: file) {
            file = "\(base)-\(n).md"
            n += 1
        }
        return file
    }

    /// Everything but RFC 3986's unreserved characters is percent-encoded.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}
