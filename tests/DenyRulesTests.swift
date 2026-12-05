import Foundation

let denyRulesTests: [(String, () throws -> Void)] = [
    ("testDenyRuleFindsTheBlockingRule", testDenyRuleFindsTheBlockingRule),
    ("testDenyRuleLegacyPrefixAndToolName", testDenyRuleLegacyPrefixAndToolName),
    ("testRefusalNoteSaysWhy", testRefusalNoteSaysWhy),
    ("testDenyRulesLoad", testDenyRulesLoad),
]

private let daxDeny = DenyRules(rules: ["Read(~/.ssh/**)", "Bash(find * -delete*)", "Bash(find * -exec*)", "Bash(git * --output*)"])
private func bash(_ command: String) -> PermissionDenial { PermissionDenial(toolName: "Bash", toolUseID: "t1", detail: command) }

/// What she ran on 2026-12-05: Claude Code refused it without asking, so the panel had nothing to approve.
func testDenyRuleFindsTheBlockingRule() {
    let ran = #"ls -la /a /b; echo ---; find /a /b -type f -exec ls -l {} \; ; echo ---; diff -rq /a /b"#
    check(daxDeny.rule(denying: bash(ran)) == "Bash(find * -exec*)", "rule \(String(describing: daxDeny.rule(denying: bash(ran))))")
    check(daxDeny.rule(denying: bash("find . -name '*.md'")) == nil, "plain find blocked")
    check(daxDeny.rule(denying: bash("ls -la && git log --oneline")) == nil, "ls and git log blocked")
    check(daxDeny.rule(denying: PermissionDenial(toolName: "Write", toolUseID: "t2", detail: "/tmp/x")) == nil, "write blocked")
}

func testDenyRuleLegacyPrefixAndToolName() {
    let rules = DenyRules(rules: ["Bash(rm:*)", "WebFetch"])
    check(rules.rule(denying: bash("rm -rf build")) == "Bash(rm:*)" && rules.rule(denying: bash("rm")) == "Bash(rm:*)", "rm not blocked")
    check(rules.rule(denying: bash("rmdir build")) == nil, "rmdir blocked by rm:*")
    check(rules.rule(denying: PermissionDenial(toolName: "WebFetch", toolUseID: "t3", detail: "https://x")) == "WebFetch", "tool rule")
}

func testRefusalNoteSaysWhy() {
    let blocked = DenyRules.note(for: [bash("find . -exec cat {} +")], settingsPath: "~/repos/dax/.claude/settings.json", deny: daxDeny)
    check(blocked.contains("Bash(find * -exec*)") && blocked.contains("can't be approved here") && !blocked.contains("Allow it"),
          "blocked note \(blocked)")
    let other = DenyRules.note(for: [bash("make build")], settingsPath: "~/repos/dax/.claude/settings.json", deny: daxDeny)
    check(other.contains("Allow it in ~/repos/dax/.claude/settings.json"), "other note \(other)")
}

func testDenyRulesLoad() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rr-deny-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    try Data(#"{"permissions": {"allow": ["Bash(ls *)"], "deny": ["Bash(find * -exec*)", 7]}}"#.utf8)
        .write(to: dir.appendingPathComponent(".claude/settings.json"))
    check(DenyRules.load(workdir: dir.path).rules == ["Bash(find * -exec*)"], "rules \(DenyRules.load(workdir: dir.path).rules)")
    check(DenyRules.load(workdir: dir.appendingPathComponent("none").path).rules.isEmpty, "missing settings gave rules")
}
