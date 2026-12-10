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
                               arrays: ["checklist": "3-6 short scope items the team is checking, shown on Josh's dispatch confirmation panel"],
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
        MCPTool(name: "show_panel",
                description: "Show a structured OPS panel beside COMMS (not the conversation log) instead of reading a list aloud: telemetry fields, a checklist, tagged items, or links. Use it whenever the answer has a table, several items, numbers to compare or links, and whenever Josh asks to see something on the panel. Then speak one short pointer sentence. Not for a trivial one-sentence answer.",
                schema: showPanelSchema),
        MCPTool(name: BrowserTools.listTabs,
                description: "List Ready Room's open browser tabs: id, rail or drawer window, active state, URL and title. Read-only.",
                schema: schema([:], required: [])),
        MCPTool(name: BrowserTools.pageText,
                description: "Read the visible text of one Ready Room browser tab. Read-only; use an id returned by browser_list_tabs.",
                schema: schema(["id": "The tab UUID returned by browser_list_tabs"], required: ["id"])),
    ]

    /// `show_panel` takes objects in its arrays, which `schema` doesn't cover, so it's written out.
    private static let showPanelSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "kind": ["type": "string", "enum": ["dispatch", "brief", "status", "approval"],
                     "description": "Which panel: dispatch (away team sent), brief (status summary), status (relay), approval (a decision needed)"],
            "title": ["type": "string", "description": "Headline, \(DaxPanelPayload.titleLimit) characters at most"],
            "subtitle": ["type": "string", "description": "One supporting line"],
            "mission_ids": ["type": "array", "items": ["type": "string"], "description": "Mission ids it's about, like M13"],
            "fields": ["type": "array", "description": "Telemetry readout pairs",
                       "items": ["type": "object",
                                 "properties": ["label": ["type": "string"], "value": ["type": "string"],
                                                "tone": ["type": "string", "description": "normal, accent, info, warn, alert or dim"]],
                                 "required": ["label", "value"]]],
            "checklist": ["type": "array", "description": "Tickable scope items",
                          "items": ["type": "object",
                                    "properties": ["text": ["type": "string"], "checked": ["type": "boolean"],
                                                   "detail": ["type": "string"]],
                                    "required": ["text"]]],
            "items": ["type": "array", "description": "Tagged one-line entries",
                      "items": ["type": "object",
                                "properties": ["tag": ["type": "string"], "text": ["type": "string"],
                                               "tone": ["type": "string", "description": "normal, accent, info, warn, alert or dim"]],
                                "required": ["text"]]],
            "links": ["type": "array", "description": "Action chips: https URLs, file paths, or mission:<ID>",
                      "items": ["type": "object",
                                "properties": ["label": ["type": "string"], "target": ["type": "string"]],
                                "required": ["label", "target"]]],
        ],
        "required": ["kind", "title"],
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
    static func callDax(_ name: String, _ args: [String: Any], control: MissionControl,
                        panel: DaxPanelModel? = nil, now: Date = Date()) -> (text: String, isError: Bool) {
        switch name {
        case "start_mission":
            let fields = strings(args, ["title", "description", "brief"])
            guard fields.missing.isEmpty else { return missing(fields.missing) }
            let title = String(fields.values["title"]!.prefix(titleLimit)).trimmingCharacters(in: .whitespaces)
            let checklist = stringArray(args["checklist"])
            let description = fields.values["description"]!
            switch control.start(title: title, description: description, brief: fields.values["brief"]!) {
            case .running(let id):
                return dispatched(id, out: ["id": id, "status": "running"], control: control, panel: panel,
                                  title: title, description: description, checklist: checklist, now: now)
            case .queued(let id, let ahead):
                return dispatched(id, out: ["id": id, "status": "queued", "ahead": ahead], control: control, panel: panel,
                                  title: title, description: description, checklist: checklist, now: now)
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
        case "show_panel":
            return showPanel(args, panel: panel)
        default:
            return ("Unknown tool \(name).", true)
        }
    }

    /// Browser reads need to await WebKit. Everything else keeps the synchronous mission/panel path above.
    @MainActor
    static func callDaxAsync(_ name: String, _ args: [String: Any], control: MissionControl,
                             panel: DaxPanelModel? = nil, browser: BrowserToolSource? = nil,
                             now: Date = Date()) async -> (text: String, isError: Bool) {
        if BrowserTools.handles(name) { return await BrowserTools.call(name, args, source: browser) }
        return callDax(name, args, control: control, panel: panel, now: now)
    }

    /// The reply to a mission that just started or queued, and the dispatch confirmation on the ops panel.
    @MainActor
    private static func dispatched(_ id: String, out: [String: Any], control: MissionControl, panel: DaxPanelModel?,
                                   title: String, description: String, checklist: [String],
                                   now: Date) -> (text: String, isError: Bool) {
        var out = out
        let mission = control.missions.first(where: { $0.id == id })
        if let leader = mission?.leader?.name { out["leader"] = leader }
        panel?.recordMissionDispatch(id: id, title: title, description: description, leader: mission?.leader?.firstName,
                                     checklist: checklist, now: now)
        return (json(out), false)
    }

    /// `show_panel`: parse what came, sanitize it (caps, defaults, trimming) and put it on the ops panel.
    @MainActor
    private static func showPanel(_ args: [String: Any], panel: DaxPanelModel?) -> (text: String, isError: Bool) {
        let required = strings(args, ["kind", "title"])
        guard required.missing.isEmpty else { return missing(required.missing) }
        let kind = DaxPanelKind(rawValue: required.values["kind"]!.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .brief
        let checklist = dictionaries(args["checklist"]).enumerated().compactMap { index, d -> DaxPanelCheckItem? in
            guard let text = d["text"] as? String else { return nil }
            return DaxPanelCheckItem(id: "check-\(index)", text: text, checked: d["checked"] as? Bool ?? false,
                                     detail: d["detail"] as? String)
        }
        let items = dictionaries(args["items"]).enumerated().compactMap { index, d -> DaxPanelListItem? in
            guard let text = d["text"] as? String else { return nil }
            return DaxPanelListItem(id: "item-\(index)", tag: d["tag"] as? String, text: text,
                                    tone: DaxPanelTone.parse(d["tone"] as? String))
        }
        let payload = DaxPanelPayload.sanitized(
            kind: kind,
            title: required.values["title"]!,
            subtitle: args["subtitle"] as? String,
            missionIDs: stringArray(args["mission_ids"]),
            fields: dictionaries(args["fields"]).compactMap { d in
                guard let label = d["label"] as? String, let value = d["value"] as? String else { return nil }
                return DaxPanelField(label: label, value: value, tone: DaxPanelTone.parse(d["tone"] as? String))
            },
            checklist: checklist,
            items: items,
            links: dictionaries(args["links"]).compactMap { d in
                guard let label = d["label"] as? String, let target = d["target"] as? String else { return nil }
                return DaxPanelLink(label: label, target: target)
            })
        panel?.present(payload)
        return (json(["status": "shown", "title": payload.title]), false)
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

    /// An optional array-of-strings argument, dropping anything that isn't one.
    private static func stringArray(_ value: Any?) -> [String] {
        (value as? [Any])?.compactMap { $0 as? String } ?? []
    }

    /// An optional array-of-objects argument, dropping anything that isn't one.
    private static func dictionaries(_ value: Any?) -> [[String: Any]] {
        (value as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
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
