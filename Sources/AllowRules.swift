import Foundation

/// The allow rules Ready Room saves when you click ALWAYS ALLOW, and how it matches a question against them.
/// Dax's settings may still say "ask" for a tool, and an ask rule beats `--allowedTools`, so matching happens
/// here: a question a saved rule covers is answered before it's shown.
enum AllowRules {
    /// Every rule this question needs, or none when it can't be saved safely. Never a bare Bash, Write or Edit:
    /// a bare tool rule would allow every call of it, not just this one.
    static func rules(for request: PermissionRequest) -> [String] {
        let tool = request.toolName
        if tool.hasPrefix("mcp__") || tool == "Skill" { return [tool] }
        if tool == "Bash" {
            guard let command = request.input["command"]?.string, !command.isEmpty else { return [] }
            var seen = Set<String>()
            return ToolRulePattern.parts(of: command).map { "Bash(\($0))" }.filter { seen.insert($0).inserted }
        }
        if let key = MissionPaths.writeTools[tool] {
            guard let raw = request.input[key]?.string, let path = savable(raw) else { return [] }
            return ["\(tool)(\(path))"]
        }
        if tool == "WebFetch" {
            guard let raw = request.input["url"]?.string ?? request.detail,
                  let host = URL(string: raw)?.host?.lowercased(), !host.isEmpty else { return [] }
            return ["WebFetch(domain:\(host))"]
        }
        return []
    }

    /// The button's tooltip: each exact rule, one per line. Nil when there's nothing safe to save.
    static func rule(for request: PermissionRequest) -> String? {
        let all = rules(for: request)
        return all.isEmpty ? nil : all.joined(separator: "\n")
    }

    /// Whether Ready Room may answer this question itself. Every part of a compound Bash command has to match,
    /// and a bare tool rule matches any call of that tool.
    static func matches(_ request: PermissionRequest, _ rules: [String]) -> Bool {
        if rules.contains(request.toolName) { return true }
        if request.toolName == "Bash" {
            guard let command = request.input["command"]?.string else { return false }
            let parts = ToolRulePattern.parts(of: command)
            guard !parts.isEmpty else { return false }
            let patterns = rules.compactMap { ToolRulePattern.argument(of: $0, tool: "Bash") }
            return parts.allSatisfy { part in patterns.contains { ToolRulePattern.matches(part, $0) } }
        }
        let needed = Self.rules(for: request)
        return !needed.isEmpty && needed.allSatisfy { covered($0, by: rules) }
    }

    /// Whether a saved rule already covers `rule`, so it isn't saved twice.
    static func covered(_ rule: String, by rules: [String]) -> Bool {
        if rules.contains(rule) { return true }
        let tool = ToolRulePattern.tool(of: rule)
        if rules.contains(tool) { return true }
        guard tool == "Bash", let part = ToolRulePattern.argument(of: rule, tool: "Bash") else { return false }
        return rules.compactMap { ToolRulePattern.argument(of: $0, tool: "Bash") }
            .contains { ToolRulePattern.matches(part, $0) }
    }

    /// An absolute path that a `Tool(path)` rule can hold, with symlinks resolved so a link can't get around it.
    /// Parentheses and line breaks would end the rule early, so those paths aren't saved.
    private static func savable(_ raw: String) -> String? {
        guard raw.hasPrefix("/"), clean(raw), let path = MissionPaths.resolved(raw), clean(path) else { return nil }
        return path
    }

    private static func clean(_ path: String) -> Bool {
        !path.contains("(") && !path.contains(")") && !path.contains("\n") && !path.contains("\r")
    }
}
