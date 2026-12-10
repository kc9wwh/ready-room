import Foundation

let allowRulesTests: [(String, () throws -> Void)] = [
    ("testAllowRuleForEachTool", testAllowRuleForEachTool),
    ("testAllowRuleNilCases", testAllowRuleNilCases),
    ("testAllowRuleResolvesSymlink", testAllowRuleResolvesSymlink),
    ("testAllowMatchesCompoundBash", testAllowMatchesCompoundBash),
    ("testAllowCovered", testAllowCovered),
]

private func req(_ tool: String, _ key: String? = nil, _ value: String? = nil) -> PermissionRequest {
    var input: [String: JSONValue] = [:]
    if let key, let value { input[key] = .string(value) }
    return PermissionRequest(requestID: "r", toolName: tool, toolUseID: "t", detail: value, input: .object(input))
}

func testAllowRuleForEachTool() {
    check(AllowRules.rules(for: req("mcp__ready-room__show_panel")) == ["mcp__ready-room__show_panel"], "mcp tool")
    check(AllowRules.rules(for: req("Skill")) == ["Skill"], "skill")
    check(AllowRules.rules(for: req("Bash", "command", "ls -la")) == ["Bash(ls -la)"], "bash")
    check(AllowRules.rules(for: req("Bash", "command", "ls -la; git status")) == ["Bash(ls -la)", "Bash(git status)"],
          "compound bash")
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("rr-allow-\(UUID().uuidString).md").path
    guard let resolved = MissionPaths.resolved(file) else { return check(false, "couldn't resolve \(file)") }
    for tool in ["Write", "Edit", "MultiEdit"] {
        check(AllowRules.rules(for: req(tool, "file_path", file)) == ["\(tool)(\(resolved))"], "\(tool)")
    }
    check(AllowRules.rules(for: req("NotebookEdit", "notebook_path", file)) == ["NotebookEdit(\(resolved))"], "notebook")
    check(AllowRules.rules(for: req("WebFetch", "url", "https://Example.com/a?b=c")) == ["WebFetch(domain:example.com)"], "webfetch")
    let computed = AllowRules.rules(for: req("Bash", "command", "ls")) + AllowRules.rules(for: req("Write", "file_path", file))
    check(!computed.contains { ["Bash", "Write", "Edit"].contains($0) }, "bare rule saved: \(computed)")
}

func testAllowRuleNilCases() {
    check(AllowRules.rules(for: req("Bash")).isEmpty, "bash without a command")
    check(AllowRules.rules(for: req("Write", "file_path", "notes.md")).isEmpty, "relative path")
    check(AllowRules.rules(for: req("Write", "file_path", "/tmp/a(b).md")).isEmpty, "parentheses")
    check(AllowRules.rules(for: req("Write", "file_path", "/tmp/a\nb.md")).isEmpty, "line break")
    check(AllowRules.rules(for: req("Read", "file_path", "/tmp/x")).isEmpty, "unknown tool")
    check(AllowRules.rules(for: req("WebFetch", "url", "not a url")).isEmpty, "bad url")
    check(AllowRules.rule(for: req("Read")) == nil, "nil tooltip")
}

func testAllowRuleResolvesSymlink() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("rr-allow-link-\(UUID().uuidString)")
    let target = base.appendingPathComponent("real")
    let link = base.appendingPathComponent("link")
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    defer { try? FileManager.default.removeItem(at: base) }
    let asked = link.appendingPathComponent("draft.md").path
    guard let real = MissionPaths.resolved(target.appendingPathComponent("draft.md").path) else {
        return check(false, "couldn't resolve the target")
    }
    let rules = AllowRules.rules(for: req("Write", "file_path", asked))
    check(rules == ["Write(\(real))"], "symlink not resolved: \(rules)")
    check(AllowRules.matches(req("Write", "file_path", asked), rules), "the same link doesn't match its rule")
}

func testAllowMatchesCompoundBash() {
    let both = req("Bash", "command", "ls -la; git status")
    check(!AllowRules.matches(both, ["Bash(ls -la)"]), "half a compound command matched")
    check(AllowRules.matches(both, ["Bash(ls -la)", "Bash(git status)"]), "both parts")
    check(AllowRules.matches(req("Bash", "command", "git status"), ["Bash(git:*)"]), "legacy prefix")
    check(AllowRules.matches(both, ["Bash"]), "bare tool rule")
    check(!AllowRules.matches(req("Bash", "command", "rm -rf /"), ["Bash(ls)"]), "unrelated command")
}

func testAllowCovered() {
    check(AllowRules.covered("Bash(git status)", by: ["Bash(git:*)"]), "prefix covers")
    check(AllowRules.covered("Bash(git status)", by: ["Bash(git *)"]), "wildcard covers")
    check(AllowRules.covered("Write(/a/b)", by: ["Write(/a/b)"]), "exact")
    check(AllowRules.covered("Write(/a/b)", by: ["Write"]), "bare tool covers")
    check(!AllowRules.covered("Write(/a/b)", by: ["Write(/a/c)"]), "another path")
    check(!AllowRules.covered("Bash(ls)", by: ["Bash(git:*)"]), "another command")
}
