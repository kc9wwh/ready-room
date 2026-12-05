import Foundation

let missionRunTests: [(String, () throws -> Void)] = [
    ("testResultParsesTaggedBlock", testResultParsesTaggedBlock),
    ("testResultUsesLastBlock", testResultUsesLastBlock),
    ("testResultFallsBack", testResultFallsBack),
    ("testResultBadJSONFallsBack", testResultBadJSONFallsBack),
    ("testRulesNameTheFolder", testRulesNameTheFolder),
    ("testRulesAskForPlainReads", testRulesAskForPlainReads),
    ("testArgumentsShape", testArgumentsShape),
    ("testArgumentsResume", testArgumentsResume),
    ("testFirstPromptHasFolder", testFirstPromptHasFolder),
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

func testRulesNameTheFolder() {
    let text = MissionRules.text(folder: "/r/m1")
    check(text.contains("/r/m1") && text.contains("issue_link") && text.contains("mission-result"), "rules \(text)")
}

/// A live mission read issues in a shell loop, which no allow rule matches, so a read waited on its card.
func testRulesAskForPlainReads() {
    let text = MissionRules.text(folder: "/r/m1")
    check(text.contains("one plain command per call"), "rules \(text)")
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

func testFirstPromptHasFolder() {
    check(MissionPrompt.first(brief: "Draft the FR", folder: "/r/m1") == "Draft the FR\n\nYour folder: /r/m1", "first prompt")
}
