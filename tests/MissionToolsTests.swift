import Foundation

let missionToolsTests: [(String, () throws -> Void)] = [
    ("testStartMissionTool", testStartMissionTool),
    ("testStartMissionToolFolderFailure", testStartMissionToolFolderFailure),
    ("testListMissionsTool", testListMissionsTool),
    ("testUnknownIdTool", testUnknownIdTool),
    ("testMissingArgTool", testMissingArgTool),
    ("testIssueLinkEncodes", testIssueLinkEncodes),
    ("testIssueLinkTooLong", testIssueLinkTooLong),
    ("testIssueLinkBodiesDontOverwrite", testIssueLinkBodiesDontOverwrite),
    ("testFullDetail", testFullDetail),
    ("testListShowsWhatItWaitsOn", testListShowsWhatItWaitsOn),
    ("testIssueTemplateURL", testIssueTemplateURL),
    ("testIssueTemplateIsVerbatim", testIssueTemplateIsVerbatim),
    ("testIssueTemplateNotFoundListsOthers", testIssueTemplateNotFoundListsOthers),
    ("testIssueTemplateFailures", testIssueTemplateFailures),
    ("testMissionToolsAreAllowed", testMissionToolsAreAllowed),
    ("testToolDescriptionsCoverRedos", testToolDescriptionsCoverRedos),
    ("testStartMissionTriggersDispatchConfirmationWithChecklist", testStartMissionTriggersDispatchConfirmationWithChecklist),
    ("testShowPanelPresentsStructuredPayload", testShowPanelPresentsStructuredPayload),
    ("testShowPanelCapsAndDefaults", testShowPanelCapsAndDefaults),
    ("testShowPanelRejectsMissingTitle", testShowPanelRejectsMissingTitle),
    ("testBrowserToolsListAndReadPage", testBrowserToolsListAndReadPage),
    ("testBrowserToolRejectsBadRequests", testBrowserToolRejectsBadRequests),
    ("testEveryDaxToolIsPreapproved", testEveryDaxToolIsPreapproved),
]

private let longCommand = "gh issue list -R fleetdm/fleet --label customer-acme --state open --json number,title,labels,assignees --limit 200 | jq '.[] | .number'"

private func asking(_ id: String, _ tool: String, _ input: JSONValue) -> PermissionRequest {
    PermissionRequest(requestID: id, toolName: tool, toolUseID: "t-\(id)", detail: input.toolDetail, input: input)
}

/// A mission tool call, run to its end. `fetch` stands in for GitHub.
private func callMission(_ name: String, _ args: [String: Any], folder: String = "/tmp/rr-mission",
                         fetch: @escaping IssueTemplate.Fetch = { _ in throw URLError(.notConnectedToInternet) }) -> (text: String, isError: Bool) {
    nonisolated(unsafe) let args = args
    return blocking { await MissionTools.callMission(name, args, folder: folder, fetch: fetch) } ?? ("never answered", true)
}

/// Answers each URL from `pages` (status and body); anything else is a 404. Records what was asked for.
private func github(_ pages: [String: (Int, String)], asked: Box<[String]> = Box([])) -> IssueTemplate.Fetch {
    { url in
        asked.value.append(url.absoluteString)
        let page = pages[url.absoluteString] ?? (404, "404: Not Found")
        return (Data(page.1.utf8), page.0)
    }
}

private let rawFR = "https://raw.githubusercontent.com/fleetdm/fleet/HEAD/.github/ISSUE_TEMPLATE/feature-request.md"
private let templateList = "https://api.github.com/repos/fleetdm/fleet/contents/.github/ISSUE_TEMPLATE"

private func object(_ text: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(text.utf8)) }

@MainActor
private final class FakeBrowserTools: BrowserToolSource {
    let id = UUID()
    var asked: UUID?

    func browserToolTabs() -> [BrowserToolTab] {
        [BrowserToolTab(id: id, window: "rail", active: true,
                        url: URL(string: "https://example.com/docs"), title: "Docs")]
    }

    func browserToolPageText(id: UUID) async -> (tab: BrowserToolTab, text: String)? {
        asked = id
        await Task.yield()
        guard id == self.id else { return nil }
        return (browserToolTabs()[0], "Readable page text")
    }
}

private let resultReply = """
Done.
```mission-result
{"summary":"FR drafted","links":[{"label":"Create issue","target":"https://github.com/x"}],"assumptions":["a"]}
```
"""

func testStartMissionTool() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        let r = MissionTools.callDax("start_mission", ["title": "Acme FR", "description": "From the call", "brief": "Draft it"], control: rig.control)
        let leader = rig.mission("M1")?.leader?.name ?? ""
        check(!r.isError && (object(r.text) as? NSDictionary) == ["id": "M1", "status": "running", "leader": leader], "start \(r)")
        check(rig.mission("M1")?.brief == "Draft it", "brief not passed")
    }
}

func testStartMissionToolFolderFailure() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("mission-root-file-\(UUID().uuidString)")
    try Data("x".utf8).write(to: file)
    onMain {
        let rig = MissionRig(root: file.path)
        let r = MissionTools.callDax("start_mission", ["title": "Acme FR", "description": "d", "brief": "b"], control: rig.control)
        check(r.isError && r.text.hasPrefix("M1 couldn't start. Couldn't make its folder"), "start \(r)")
    }
}

func testListMissionsTool() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch("Acme FR")
        rig.agent.stream("M1", .tools([ToolCall(name: "mcp__claude_ai_Slack__slack_read_thread", input: nil)]))
        rig.launch("Globex script")
        rig.clock.value = at(2026, 12, 5, 9, 5)
        rig.agent.finish("M2", turn(resultReply))
        check(spin { rig.status("M2") == .done }, "not done")
        let r = MissionTools.callDax("list_missions", [:], control: rig.control, now: at(2026, 12, 5, 9, 10))
        let list = object(r.text) as? [[String: Any]] ?? []
        check(!r.isError && list.count == 2, "list \(r.text)")
        let running = list.first ?? [:], done = list.last ?? [:]
        check(running["id"] as? String == "M1" && running["title"] as? String == "Acme FR" && running["status"] as? String == "ACT",
              "running \(running)")
        check(running["activity"] as? String == "READING SLACK…" && running["minutes"] as? Int == 10, "running detail \(running)")
        check(running["leader"] as? String == rig.mission("M1")?.leader?.name, "running leader \(running)")
        check(done["status"] as? String == "DONE" && done["summary"] as? String == "FR drafted" && done["minutes"] as? Int == 5, "done \(done)")
        check(done["leader"] as? String == rig.mission("M2")?.leader?.name, "done leader \(done)")
        check((done["links"] as? [[String: String]]) == [["label": "Create issue", "target": "https://github.com/x"]], "links \(done)")
    }
}

func testUnknownIdTool() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        let r = MissionTools.callDax("message_mission", ["id": "M9", "message": "x"], control: rig.control)
        check(r.isError && r.text == "No mission M9. Current: M1.", "unknown \(r)")
        let none = MissionTools.callDax("cancel_mission", ["id": "M9"], control: MissionRig().control)
        check(none.isError && none.text == "No mission M9. There are none.", "none \(none)")
    }
}

func testMissingArgTool() {
    onMain {
        let rig = MissionRig()
        let r = MissionTools.callDax("start_mission", ["title": "x", "description": "d"], control: rig.control)
        check(r.isError && r.text.contains("brief") && rig.control.missions.isEmpty, "missing \(r)")
    }
}

func testIssueLinkEncodes() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue-\(UUID().uuidString)").path
    let link = IssueLink.make(repo: "fleetdm/fleet", title: "A & B", body: "Line 1\nLine 2", labels: [":product", "customer-acme"], folder: folder)
    check(link.url == "https://github.com/fleetdm/fleet/issues/new?title=A%20%26%20B&labels=%3Aproduct%2Ccustomer-acme&body=Line%201%0ALine%202",
          "url \(link.url)")
    check(link.bodyFile == nil, "short body went to a file")
    let r = callMission("issue_link", ["repo": "fleetdm/fleet", "title": "A & B", "body": "Line 1\nLine 2",
                                       "labels": [":product", "customer-acme"]], folder: folder)
    check(!r.isError && (object(r.text) as? [String: Any])?["url"] as? String == link.url, "tool \(r)")
    let bad = callMission("issue_link", ["repo": "not a repo", "title": "t", "body": "b", "labels": []], folder: folder)
    check(bad.isError, "bad repo accepted")
}

func testIssueLinkTooLong() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue-\(UUID().uuidString)").path
    let body = String(repeating: "x", count: 10_000)
    let link = IssueLink.make(repo: "fleetdm/fleet", title: "Long", body: body, labels: [], folder: folder)
    check(!link.url.contains("body=") && link.url.count <= IssueLink.maxURL, "url \(link.url.prefix(120))")
    check(link.bodyFile == "\(folder)/issue-body-long.md", "file \(String(describing: link.bodyFile))")
    check((try? String(contentsOfFile: "\(folder)/issue-body-long.md", encoding: .utf8)) == body, "body not saved")
}

/// A call often yields more than one FR, and each link tells Josh which file to paste from.
func testIssueLinkBodiesDontOverwrite() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue-\(UUID().uuidString)").path
    let first = String(repeating: "a", count: 10_000), second = String(repeating: "b", count: 10_000)
    let a = IssueLink.make(repo: "fleetdm/fleet", title: "SCIM group sync", body: first, labels: [], folder: folder)
    let b = IssueLink.make(repo: "fleetdm/fleet", title: "Okta SSO for iOS", body: second, labels: [], folder: folder)
    let c = IssueLink.make(repo: "fleetdm/fleet", title: "SCIM group sync", body: second, labels: [], folder: folder)
    check(a.bodyFile == "\(folder)/issue-body-scim-group-sync.md" && b.bodyFile == "\(folder)/issue-body-okta-sso-for-ios.md"
          && c.bodyFile == "\(folder)/issue-body-scim-group-sync-2.md", "files \([a.bodyFile, b.bodyFile, c.bodyFile])")
    check((try? String(contentsOfFile: "\(folder)/issue-body-scim-group-sync.md", encoding: .utf8)) == first, "first body overwritten")
}

/// APPROVE shouldn't be blind: the card's one line is cut short, so the whole call is there to read.
func testFullDetail() {
    let bash = asking("r1", "Bash", .object(["command": .string(longCommand), "description": .string("List open pull requests")]))
    check(bash.fullDetail == "Bash: \(longCommand)", "bash")
    check(bash.commandText == longCommand, "bash command")
    let write = asking("r2", "Write", .object(["file_path": .string("/Users/j/repos/x/teams/globex.yml"), "content": .string("a")]))
    check(write.fullDetail == "Write: /Users/j/repos/x/teams/globex.yml", "write")
    check(write.commandText == "/Users/j/repos/x/teams/globex.yml", "write target")
    let other = asking("r3", "mcp__claude_ai_Slack__slack_send_message", .object(["channel": .string("C1"), "text": .string("hi")]))
    check(other.fullDetail == "mcp__claude_ai_Slack__slack_send_message: {\"channel\":\"C1\",\"text\":\"hi\"}", "other \(other)")
    check(other.commandText == other.fullDetail, "no command field: the whole call")
}

func testListShowsWhatItWaitsOn() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        rig.launch()
        rig.agent.emit("M1", .asked(asking("r1", "Bash", .object(["command": .string(longCommand)]))))
        check(spin { rig.status("M1") == .waiting }, "not waiting")
        let list = object(MissionTools.callDax("list_missions", [:], control: rig.control).text) as? [[String: Any]] ?? []
        check(list.first?["waitingDetail"] as? String == "Bash: \(longCommand)", "list \(list)")
    }
}

func testIssueTemplateURL() {
    check(IssueTemplate.url(repo: "fleetdm/fleet", name: "feature-request")?.absoluteString == rawFR, "plain name")
    check(IssueTemplate.url(repo: "fleetdm/fleet", name: "feature-request.md")?.absoluteString == rawFR, "name with .md")
    check(IssueTemplate.url(repo: "fleetdm/fleet", name: "bug.yml")?.absoluteString
          == "https://raw.githubusercontent.com/fleetdm/fleet/HEAD/.github/ISSUE_TEMPLATE/bug.yml", "issue form")
    check(IssueTemplate.url(repo: "fleetdm/.github", name: "bug-report") != nil, "an org's .github repo")
    for (repo, name) in [("not a repo", "x"), ("../fleet", "x"), ("fleetdm/..", "x"), ("fleetdm", "x"), ("fleetdm/fleet/x", "y"),
                         ("fleetdm/fleet", ""), ("fleetdm/fleet", "../x"), ("fleetdm/fleet", "a/b"), ("fleetdm/fleet", ".."),
                         ("fleetdm/fleet", "a b"), ("fleetdm/fleet", "x?y=1")] {
        check(IssueTemplate.url(repo: repo, name: name) == nil, "accepted \(repo) \(name)")
    }
}

/// The skill's copy went stale; the template has to come back exactly as the repo has it.
func testIssueTemplateIsVerbatim() {
    let template = "---\nname: 🎁 Feature request\nabout: Request a new feature.\ntitle: ''\nlabels: ':product'\n---\n\n## Goal\n\n| User story  |\n|:---------------------------------------------------------------------------|\n| As a _________________________________________,\n"
    let asked = Box<[String]>([])
    let r = callMission("issue_template", ["repo": "fleetdm/fleet", "name": "feature-request"], fetch: github([rawFR: (200, template)], asked: asked))
    check(!r.isError && r.text == template, "template \(r)")
    check(asked.value == [rawFR], "asked \(asked.value)")
}

func testIssueTemplateNotFoundListsOthers() {
    let listing = #"[{"name":"bug-report.md","type":"file"},{"name":"config.yml","type":"file"},{"name":"feature-request.md","type":"file"},{"name":"old","type":"dir"}]"#
    let r = callMission("issue_template", ["repo": "fleetdm/fleet", "name": "fr"], fetch: github([templateList: (200, listing)]))
    check(r.isError && r.text.contains("bug-report, feature-request") && !r.text.contains("config") && !r.text.contains("old"),
          "not found \(r)")
    let none = callMission("issue_template", ["repo": "fleetdm/fleet", "name": "fr"], fetch: github([:]))
    check(none.isError && none.text.contains("fleetdm/fleet"), "no listing \(none)")
}

func testIssueTemplateFailures() {
    check(callMission("issue_template", ["repo": "fleetdm/fleet"]).isError, "missing name")
    let bad = callMission("issue_template", ["repo": "fleetdm/fleet", "name": "../../x"], fetch: github([:]))
    check(bad.isError && bad.text.contains("name"), "bad name \(bad)")
    let offline = callMission("issue_template", ["repo": "fleetdm/fleet", "name": "feature-request"])
    check(offline.isError && offline.text.contains("assumption"), "offline \(offline)")
    let busy = callMission("issue_template", ["repo": "fleetdm/fleet", "name": "feature-request"], fetch: github([rawFR: (503, "busy")]))
    check(busy.isError && busy.text.contains("503"), "503 \(busy)")
    let huge = String(repeating: "x", count: IssueTemplate.maxBytes + 1)
    check(callMission("issue_template", ["repo": "fleetdm/fleet", "name": "feature-request"], fetch: github([rawFR: (200, huge)])).isError,
          "huge template accepted")
}

/// A mission tool that isn't on the allow list waits on its card for APPROVE.
func testMissionToolsAreAllowed() {
    check(MissionTools.mission.map(\.name).contains("issue_template"), "no issue_template tool")
    for tool in MissionTools.mission {
        check(DaxConfig.defaultAllow.contains("mcp__\(MissionTools.missionServer)__\(tool.name)"), "\(tool.name) not allowed")
    }
}

/// start_mission says it starts a new one; message_mission says it's also how a finished one is told to redo
/// its work. Those lines steer a redo to the mission that already has the job.
func testToolDescriptionsCoverRedos() {
    let start = MissionTools.dax.first { $0.name == "start_mission" }
    check(start?.description.contains("new away mission") == true, "start \(String(describing: start?.description))")
    let message = MissionTools.dax.first { $0.name == "message_mission" }
    check(message?.description.contains("redo") == true, "message \(String(describing: message?.description))")
}

func testStartMissionTriggersDispatchConfirmationWithChecklist() {
    onMain {
        let rig = MissionRig()
        defer { rig.agent.drain() }
        let panel = DaxPanelModel()
        let r = MissionTools.callDax("start_mission", ["title": "Acme FR", "description": "From the call",
                                                       "brief": "Draft it", "checklist": ["Sources", "Dates"]],
                                     control: rig.control, panel: panel)
        check(!r.isError, "start \(r)")
        check(panel.isOpen && panel.payload?.kind == .dispatch, "no dispatch confirmation")
        check(panel.payload?.missionIDs == ["M1"], "mission ids \(String(describing: panel.payload?.missionIDs))")
        check(panel.payload?.checklist.map(\.text) == ["Sources", "Dates"],
              "checklist \(String(describing: panel.payload?.checklist.map(\.text)))")
        check(panel.payload?.checklist.allSatisfy { !$0.checked } == true, "scope items start unticked")
    }
}

func testShowPanelPresentsStructuredPayload() {
    onMain {
        let panel = DaxPanelModel()
        let fields: [[String: Any]] = [["label": "HOSTS", "value": "1,204", "tone": "accent"],
                                       ["label": "RISK", "value": "HIGH"]]
        let r = MissionTools.callDax("show_panel", [
            "kind": "status", "title": "Netflix · M13", "subtitle": "Away team dispatched",
            "mission_ids": ["M13"],
            "fields": fields,
            "checklist": [["text": "Check sources", "checked": true], ["text": "Verify dates"]],
            "items": [["tag": "BLOCKER", "text": "Waiting on legal", "tone": "warn"], ["text": "No blockers"]],
            "links": [["label": "Account", "target": "https://salesforce.com/001"]],
        ], control: MissionRig().control, panel: panel)
        check(!r.isError && (object(r.text) as? NSDictionary) == ["status": "shown", "title": "Netflix · M13"], "reply \(r)")
        let p = panel.payload
        check(p?.kind == .status && p?.subtitle == "Away team dispatched" && p?.missionIDs == ["M13"], "kind \(String(describing: p))")
        check(p?.fields.map(\.label) == ["HOSTS", "RISK"] && p?.fields.first?.tone == .accent && p?.fields.last?.tone == .normal,
              "fields \(String(describing: p?.fields))")
        check(p?.checklist.map(\.checked) == [true, false] && p?.checklist.first?.id == "check-0", "checklist")
        check(p?.items.first?.tag == "BLOCKER" && p?.items.first?.tone == .warn && p?.items.last?.tag == nil, "items")
        check(p?.links == [DaxPanelLink(label: "Account", target: "https://salesforce.com/001")], "links")
    }
}

func testShowPanelCapsAndDefaults() {
    onMain {
        let panel = DaxPanelModel()
        let many: [[String: Any]] = (0..<20).map { ["label": "L\($0)", "value": "V\($0)", "tone": "bogus"] }
        let r = MissionTools.callDax("show_panel", ["kind": "nonsense", "title": String(repeating: "T", count: 100),
                                                    "fields": many],
                                     control: MissionRig().control, panel: panel)
        check(!r.isError, "call \(r)")
        check(panel.payload?.kind == .brief, "unknown kind → brief: \(String(describing: panel.payload?.kind))")
        check(panel.payload?.title.count == DaxPanelPayload.titleLimit, "title capped")
        check(panel.payload?.fields.count == DaxPanelPayload.maxFields, "fields capped")
        check(panel.payload?.fields.allSatisfy { $0.tone == .normal } == true, "unknown tone → normal")
    }
}

func testShowPanelRejectsMissingTitle() {
    onMain {
        let panel = DaxPanelModel()
        let r = MissionTools.callDax("show_panel", ["kind": "brief"], control: MissionRig().control, panel: panel)
        check(r.isError && r.text.contains("title"), "missing title \(r)")
        check(!panel.isOpen && panel.payload == nil, "panel opened on a bad call")
    }
}

func testBrowserToolsListAndReadPage() {
    onMain {
        let source = FakeBrowserTools()
        let listed = blocking { await BrowserTools.call(BrowserTools.listTabs, [:], source: source) } ?? (text: "never", isError: true)
        let tabs = object(listed.text) as? [[String: Any]]
        check(!listed.isError && tabs?.count == 1, "list \(listed)")
        check(tabs?.first?["window"] as? String == "rail" && tabs?.first?["active"] as? Bool == true,
              "window and active \(String(describing: tabs))")
        check(tabs?.first?["url"] as? String == "https://example.com/docs" && tabs?.first?["title"] as? String == "Docs",
              "page metadata \(String(describing: tabs))")
        let read = blocking { await BrowserTools.call(BrowserTools.pageText, ["id": source.id.uuidString], source: source) } ?? (text: "never", isError: true)
        let page = object(read.text) as? [String: Any]
        check(!read.isError && page?["text"] as? String == "Readable page text", "async page text \(read)")
        check(source.asked == source.id, "the requested UUID reached the browser")
    }
}

func testBrowserToolRejectsBadRequests() {
    onMain {
        let source = FakeBrowserTools()
        let missing = blocking { await BrowserTools.call(BrowserTools.pageText, [:], source: source) } ?? (text: "never", isError: true)
        let malformed = blocking { await BrowserTools.call(BrowserTools.pageText, ["id": "not-a-uuid"], source: source) } ?? (text: "never", isError: true)
        let unknown = blocking { await BrowserTools.call(BrowserTools.pageText, ["id": UUID().uuidString], source: source) } ?? (text: "never", isError: true)
        let unavailable = blocking { await BrowserTools.call(BrowserTools.listTabs, [:], source: nil) } ?? (text: "never", isError: true)
        check(missing.isError && malformed.isError && unknown.isError && unavailable.isError, "all bad requests fail clearly")
        check(source.asked != nil && !unknown.text.isEmpty, "unknown ids don't return page data")
    }
}

func testEveryDaxToolIsPreapproved() {
    for tool in MissionTools.dax {
        check(ClaudeRunner.missionTools.contains("mcp__\(MissionTools.daxServer)__\(tool.name)"), "\(tool.name) not allowed")
    }
    check(MissionTools.dax.filter { BrowserTools.handles($0.name) }.count == 2, "exactly the two browser reads")
}
