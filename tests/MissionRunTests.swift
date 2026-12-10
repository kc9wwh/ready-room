import Foundation

let missionRunTests: [(String, () throws -> Void)] = [
    ("testResultParsesTaggedBlock", testResultParsesTaggedBlock),
    ("testResultUsesLastBlock", testResultUsesLastBlock),
    ("testResultFallsBack", testResultFallsBack),
    ("testResultBadJSONFallsBack", testResultBadJSONFallsBack),
    ("testRulesNameTheFolder", testRulesNameTheFolder),
    ("testRulesNameTheBriefFile", testRulesNameTheBriefFile),
    ("testRulesWriteMetadataBlock", testRulesWriteMetadataBlock),
    ("testRulesAskForPlainReads", testRulesAskForPlainReads),
    ("testRulesAskForAShortResult", testRulesAskForAShortResult),
    ("testArgumentsShape", testArgumentsShape),
    ("testArgumentsResume", testArgumentsResume),
    ("testArgumentsPlaceEffortAfterModel", testArgumentsPlaceEffortAfterModel),
    ("testFirstPromptHasFolder", testFirstPromptHasFolder),
    ("testRunnerWaitsForTheLastSave", testRunnerWaitsForTheLastSave),
    ("testTalkRulesNameTheLeader", testTalkRulesNameTheLeader),
    ("testRulesNameLeaderAndOverrideDaxPersona", testRulesNameLeaderAndOverrideDaxPersona),
    ("testRulesCheckAllPreApprovedSources", testRulesCheckAllPreApprovedSources),
    ("testTalkPromptWrapsWithDebriefFraming", testTalkPromptWrapsWithDebriefFraming),
]

private let tagged = """
I drafted the feature request.

```mission-result
{"summary":"FR drafted","links":[{"label":"Create issue","target":"https://github.com/fleetdm/fleet/issues/new?title=x"}],"assumptions":["No Gong snippet found"]}
```
"""

func testResultParsesTaggedBlock() {
    let r = MissionResult.parse(tagged)
    check(r == MissionResult(summary: "FR drafted",
                             links: [MissionLink(label: "Create issue", target: "https://github.com/fleetdm/fleet/issues/new?title=x")],
                             assumptions: ["No Gong snippet found"]), "parsed \(r)")
}

func testResultUsesLastBlock() {
    let two = """
    ```mission-result
    {"summary":"first","links":[],"assumptions":[]}
    ```
    Then more work.
    ```mission-result
    {"summary":"second","links":[],"assumptions":["a"]}
    ```
    """
    let r = MissionResult.parse(two)
    check(r.summary == "second" && r.assumptions == ["a"], "last block \(r)")
}

func testResultFallsBack() {
    let r = MissionResult.parse("Looked into it.\n\nThe findings are in findings.md.\n\n")
    check(r == MissionResult(summary: "The findings are in findings.md.", links: [], assumptions: []), "fallback \(r)")
}

func testResultBadJSONFallsBack() {
    let r = MissionResult.parse("All done.\n```mission-result\n{not json\n```")
    // The broken block is left out of the fallback summary.
    check(r == MissionResult(summary: "All done.", links: [], assumptions: []), "bad JSON \(r)")
}

private let rules = "/r/m1"
private let rulesBrief = "/missions/80926.0-m1-acme-fr.md"

func testRulesNameTheFolder() {
    let text = MissionRules.text(folder: rules, briefFile: rulesBrief)
    check(text.contains(rules) && text.contains("issue_link") && text.contains("mission-result"), "rules \(text)")
    // A skill's own copy of an issue template goes stale; the repo's is the one to follow.
    check(text.contains("issue_template") && text.contains("over any template a skill carries"), "rules don't ask for the live template")
}

/// Dax's briefs used to name a save path in her own folder, and the write then waited for an approval Josh
/// didn't want to give. The rules name the team's md brief instead, and say it wins over any path the brief names.
func testRulesNameTheBriefFile() {
    let text = MissionRules.text(folder: rules, briefFile: rulesBrief)
    check(text.contains(rulesBrief) && text.contains("your md brief"), "rules \(text)")
    check(text.contains("even if the brief names another path"), "a named path isn't overridden")
}

/// The log browser reads a metadata block off the top of each brief, so the rules ask for one.
func testRulesWriteMetadataBlock() {
    let text = MissionRules.text(folder: rules, briefFile: rulesBrief, leader: "Priya Okafor",
                                 missionNumber: "M14", stardate: "80931.5")
    check(text.contains("stardate: 80931.5"), "no stardate: \(text)")
    check(text.contains("mission_number: M14"), "no mission number: \(text)")
    check(text.contains("commander: Priya Okafor"), "no commander: \(text)")
    check(text.contains("summary:"), "no summary: \(text)")
    check(text.contains("Begin your md brief with this metadata block"), "not asked at the top: \(text)")
}

/// A live mission read issues in a shell loop, which no allow rule matches, so a read waited on its card.
func testRulesAskForPlainReads() {
    let text = MissionRules.text(folder: rules, briefFile: rulesBrief)
    check(text.contains("one plain command per call"), "rules \(text)")
}

/// A live result had long link labels and seven assumptions, mostly notes on how it worked.
func testRulesAskForAShortResult() {
    let text = MissionRules.text(folder: rules, briefFile: rulesBrief)
    check(text.contains("one word") && text.contains("at most three") && text.contains("before using"), "rules \(text)")
}

func testArgumentsShape() {
    let args = MissionArguments.make(resume: nil, model: "sonnet", rules: "R", allow: ["A", "B"], mcpConfig: "/t/c.json")
    let want = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                "--permission-prompt-tool", "stdio", "--model", "sonnet", "--append-system-prompt", "R",
                "--allowedTools", "A,B", "--disallowedTools", MissionArguments.disallowed.joined(separator: ","),
                "--mcp-config", "/t/c.json"]
    check(args == want, "arguments \(args)")
}

func testArgumentsResume() {
    let args = MissionArguments.make(resume: "s-9", model: "sonnet", rules: "R", allow: [], mcpConfig: "/t/c.json")
    check(Array(args.suffix(2)) == ["--resume", "s-9"], "resume \(args)")
}

func testArgumentsPlaceEffortAfterModel() {
    let args = MissionArguments.make(resume: nil, model: "opus", effort: .high, rules: "R", allow: [], mcpConfig: "/t/c.json")
    check(Array(args.drop { $0 != "--model" }.prefix(4)) == ["--model", "opus", "--effort", "high"], "model/effort: \(args)")
    let plain = MissionArguments.make(resume: nil, model: "sonnet", rules: "R", allow: [], mcpConfig: "/t/c.json")
    check(!plain.contains("--effort"), "effort without setting: \(plain)")
}

func testFirstPromptHasFolder() {
    check(MissionPrompt.first(brief: "Draft the FR", folder: "/r/m1") == "Draft the FR\n\nYour folder: /r/m1", "first prompt")
}

/// A turn ends at Claude Code's result, but the CLI saves the conversation before it exits. A held message
/// resumes straight away, and two CLIs on one conversation could garble it, so the next run waits for the save.
func testRunnerWaitsForTheLastSave() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rr-mission-runner-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let mark = dir.appendingPathComponent("saving").path, log = dir.appendingPathComponent("log").path
    let script = dir.appendingPathComponent("claude")
    let body = """
        #!/bin/bash
        read -r said
        [ -e "\(mark)" ] && echo overlap >> "\(log)"
        touch "\(mark)"
        echo '{"type":"system","subtype":"init","session_id":"s-run"}'
        echo '{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":5,"result":"done","session_id":"s-run","permission_denials":[]}'
        cat >/dev/null
        sleep 1
        rm -f "\(mark)"
        echo saved >> "\(log)"

        """
    try body.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    onMain {
        var cfg = DaxConfig(json: [:], home: dir)
        cfg.claudePath = script.path
        cfg.workdir = dir.path
        let runner = MissionRunner(config: cfg, missionConfig: { _ in "/dev/null" })
        let done = Box(0)
        func go(_ resume: String?) {
            Task { @MainActor in
                _ = try? await runner.run(id: "M1", prompt: "go", resume: resume, folder: dir.path,
                                          briefFile: dir.path + "/80926.0-m1-acme.md", stardate: "80926.0", leader: nil, mode: .work,
                                          permissions: { _ in }, progress: { _ in })
                done.value += 1
            }
        }
        go(nil)
        check(spin(8) { done.value == 1 }, "first run didn't finish")
        go("s-run")
        check(spin(10) { done.value == 2 }, "second run didn't finish")
        check(spin(5) { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").components(separatedBy: "saved").count == 3 },
              "saves didn't finish")
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        check(!text.contains("overlap"), "second run started while the first was saving: \(text)")
    }
}

func testTalkRulesNameTheLeader() {
    let rules = MissionRules.forRun(folder: "/r/x", briefFile: "/missions/80926.0-m1-acme-fr.md", mode: .talk(leader: "Priya Okafor"))
    check(rules.hasPrefix(MissionRules.text(folder: "/r/x", briefFile: "/missions/80926.0-m1-acme-fr.md", leader: "Priya Okafor")),
          "mission rules first")
    check(rules.contains("You are Priya Okafor, the leader") && rules.contains("one to three short spoken sentences")
          && rules.contains("don't add a mission-result block"), "talk rules")
    check(MissionRules.forRun(folder: "/r/x", briefFile: "/missions/80926.0-m1-acme-fr.md", mode: .work)
          == MissionRules.text(folder: "/r/x", briefFile: "/missions/80926.0-m1-acme-fr.md"), "work runs unchanged")
}

func testRulesNameLeaderAndOverrideDaxPersona() {
    let rules = MissionRules.text(folder: "/r/m1", briefFile: "/missions/80926.0-m1-acme-fr.md", leader: "Liam Brennan")
    check(rules.contains("You are Liam Brennan"), "work rules name the leader")
    check(rules.contains("not Dax"), "work rules override Dax's folder persona")
    let talkRules = MissionRules.talk(leader: "Liam Brennan")
    check(talkRules.contains("never say you aren't Liam Brennan") && talkRules.contains("not Dax"),
          "talk rules enforce leader identity")
}

func testRulesCheckAllPreApprovedSources() {
    let rules = MissionRules.text(folder: "/r/m1", briefFile: "/missions/80926.0-m1-acme-fr.md")
    check(rules.contains("pre-approved"), "rules clarify MCP connectors are pre-approved")
    for source in ["Slack", "Gong", "Pylon", "Salesforce"] {
        check(rules.contains(source), "rules mention \(source)")
    }
    check(rules.contains("all relevant"), "rules require checking all relevant sources")
}

func testTalkPromptWrapsWithDebriefFraming() {
    let wrapped = MissionPrompt.talk(leader: "Liam Brennan", text: "Give me the TL;DR")
    check(wrapped.contains("<debrief") && wrapped.contains("Liam Brennan") && wrapped.contains("not Dax"),
          "wrapped debrief prompt reinforces leader identity")
    check(wrapped.contains("no markdown") && wrapped.contains("no file paths"),
          "wrapped debrief prompt reinforces plain spoken prose")
    check(wrapped.hasSuffix("Give me the TL;DR"), "wrapped debrief prompt preserves user text")
}
