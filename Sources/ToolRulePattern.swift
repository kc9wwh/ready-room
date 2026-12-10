import Foundation

/// How Claude Code writes and matches tool permission rules: `Tool`, or `Tool(pattern)` with `*` wildcards and
/// the older `prefix:*` form. Shared by the deny rules Ready Room reads and the allow rules it saves.
enum ToolRulePattern {
    /// A compound command's parts, split at ;, &, | and line breaks, since Claude Code checks each one.
    static func parts(of command: String) -> [String] {
        command.components(separatedBy: CharacterSet(charactersIn: ";&|\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// `*` matches anything; the older `prefix:*` form matches the command alone or with arguments.
    static func matches(_ part: String, _ pattern: String) -> Bool {
        if pattern.hasSuffix(":*") {
            let prefix = String(pattern.dropLast(2))
            return part == prefix || part.hasPrefix(prefix + " ")
        }
        let regex = "^" + pattern.components(separatedBy: "*").map(NSRegularExpression.escapedPattern(for:)).joined(separator: ".*") + "$"
        return part.range(of: regex, options: .regularExpression) != nil
    }

    /// What's inside a `Tool(...)` rule, or nil for a bare tool rule or another tool's rule.
    static func argument(of rule: String, tool: String) -> String? {
        let head = tool + "("
        guard rule.hasPrefix(head), rule.hasSuffix(")") else { return nil }
        return String(rule.dropFirst(head.count).dropLast())
    }

    /// The tool a rule names, with or without a pattern.
    static func tool(of rule: String) -> String {
        rule.firstIndex(of: "(").map { String(rule[..<$0]) } ?? rule
    }
}
