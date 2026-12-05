import Foundation

/// The deny rules in Dax's folder settings. Claude Code refuses whatever they match without asking, so the panel has
/// no question to show. Ready Room reads them, and never writes that file, only to say which rule did it.
struct DenyRules {
    let rules: [String]

    static func load(workdir: String) -> DenyRules {
        let url = URL(fileURLWithPath: workdir).appendingPathComponent(".claude/settings.json")
        guard let data = try? Data(contentsOf: url),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let deny = (json["permissions"] as? [String: Any])?["deny"] as? [Any] else { return DenyRules(rules: []) }
        return DenyRules(rules: deny.compactMap { $0 as? String })
    }

    /// The rule that refused it: a rule naming the whole tool, or a Bash rule that matches part of the command.
    func rule(denying denial: PermissionDenial) -> String? {
        rules.first { rule in
            if rule == denial.toolName { return true }
            guard denial.toolName == "Bash", let command = denial.detail, rule.hasPrefix("Bash("), rule.hasSuffix(")") else { return false }
            let pattern = String(rule.dropFirst(5).dropLast())
            return Self.parts(of: command).contains { Self.matches($0, pattern) }
        }
    }

    /// NEEDS APPROVAL's last line: which rule refused it, or where to allow it.
    static func note(for denials: [PermissionDenial], settingsPath: String, deny: DenyRules) -> String {
        if let rule = denials.lazy.compactMap(deny.rule(denying:)).first {
            return "\(settingsPath) denies \(rule), so it can't be approved here. Run it in Claude Code."
        }
        return "Allow it in \(settingsPath), or run it in Claude Code"
    }

    /// A compound command's parts, split at ;, &, | and line breaks, since Claude Code checks each one.
    private static func parts(of command: String) -> [String] {
        command.components(separatedBy: CharacterSet(charactersIn: ";&|\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// `*` matches anything; the older `prefix:*` form matches the command alone or with arguments.
    private static func matches(_ part: String, _ pattern: String) -> Bool {
        if pattern.hasSuffix(":*") {
            let prefix = String(pattern.dropLast(2))
            return part == prefix || part.hasPrefix(prefix + " ")
        }
        let regex = "^" + pattern.components(separatedBy: "*").map(NSRegularExpression.escapedPattern(for:)).joined(separator: ".*") + "$"
        return part.range(of: regex, options: .regularExpression) != nil
    }
}
