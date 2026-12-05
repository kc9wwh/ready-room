import Foundation

let missionToolsTests: [(String, () throws -> Void)] = [
    ("testStartMissionTool", testStartMissionTool),
    ("testListMissionsTool", testListMissionsTool),
    ("testUnknownIdTool", testUnknownIdTool),
    ("testMissingArgTool", testMissingArgTool),
    ("testIssueLinkEncodes", testIssueLinkEncodes),
    ("testIssueLinkTooLong", testIssueLinkTooLong),
]

private func object(_ text: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(text.utf8)) }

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
        check(!r.isError && (object(r.text) as? NSDictionary) == ["id": "M1", "status": "running"], "start \(r)")
        check(rig.mission("M1")?.brief == "Draft it", "brief not passed")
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
        check(done["status"] as? String == "DONE" && done["summary"] as? String == "FR drafted" && done["minutes"] as? Int == 5, "done \(done)")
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
    let r = MissionTools.callMission("issue_link", ["repo": "fleetdm/fleet", "title": "A & B", "body": "Line 1\nLine 2",
                                                    "labels": [":product", "customer-acme"]], folder: folder)
    check(!r.isError && (object(r.text) as? [String: Any])?["url"] as? String == link.url, "tool \(r)")
    let bad = MissionTools.callMission("issue_link", ["repo": "not a repo", "title": "t", "body": "b", "labels": []], folder: folder)
    check(bad.isError, "bad repo accepted")
}

func testIssueLinkTooLong() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue-\(UUID().uuidString)").path
    let body = String(repeating: "x", count: 10_000)
    let link = IssueLink.make(repo: "fleetdm/fleet", title: "Long", body: body, labels: [], folder: folder)
    check(!link.url.contains("body=") && link.url.count <= IssueLink.maxURL, "url \(link.url.prefix(120))")
    check(link.bodyFile == "\(folder)/issue-body.md", "file \(String(describing: link.bodyFile))")
    check((try? String(contentsOfFile: "\(folder)/issue-body.md", encoding: .utf8)) == body, "body not saved")
}
