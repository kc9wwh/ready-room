import Foundation

/// The debrief display's words: its bars, its readouts and its TO CHECK label. tests/DebriefChromeTests.swift
/// covers them. Labels are uppercase; the flag text and the log stay sentence case and aren't built here.
enum DebriefChrome {
    /// The top bar: "AWAY TEAM M1 · PRIYA OKAFOR".
    static func topBar(id: String, leader: String?) -> String {
        guard let name = cleaned(leader) else { return "AWAY TEAM \(id)" }
        return "AWAY TEAM \(id) · \(name.uppercased())"
    }

    /// The bottom bar, never blank: "PRIYA OKAFOR · TEAM LEADER", or "AWAY TEAM M3 · DEBRIEF" with no leader.
    static func bottomBar(id: String, leader: String?) -> String {
        guard let name = cleaned(leader) else { return "AWAY TEAM \(id) · DEBRIEF" }
        return "\(name.uppercased()) · TEAM LEADER"
    }

    /// "TO CHECK · 1 OF 3 CLEARED", or plain "TO CHECK" when there are no flags.
    static func toCheck(cleared: Int, total: Int) -> String {
        guard total > 0 else { return "TO CHECK" }
        return "TO CHECK · \(min(max(0, cleared), total)) OF \(total) CLEARED"
    }

    /// The leader and how long the team has been out: "PRIYA · 14:05". Minutes keep counting past the hour.
    static func clock(first: String, seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return "\(first.uppercased()) · " + String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// The summary line, "DRAFTED AN FR FOR SCIM GROUP SYNC · 3 LINKS", comes in two parts so the view can
    /// truncate the words and keep the count. The words: the result's first sentence, or the mission's
    /// description when there's no result yet.
    static func summaryText(summary: String?, fallback: String) -> String {
        (cleaned(summary).map(firstSentence) ?? fallback.trimmingCharacters(in: .whitespacesAndNewlines)).uppercased()
    }

    /// "· 3 LINKS", or nil without links.
    static func linkCount(_ links: Int) -> String? {
        guard links > 0 else { return nil }
        return "· \(links) \(links == 1 ? "LINK" : "LINKS")"
    }

    /// The LOG rail panel's code: how many lines the debrief holds, two digits.
    static func logCode(lines: Int) -> String { String(format: "%02d", max(0, lines)) }

    private static func cleaned(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// Up to the first ".", "!" or "?" that ends a word, without it.
    private static func firstSentence(_ s: String) -> String {
        let chars = Array(s)
        for (i, c) in chars.enumerated() where ".!?".contains(c) {
            if i + 1 == chars.count || chars[i + 1].isWhitespace {
                return String(chars[..<i]).trimmingCharacters(in: .whitespaces)
            }
        }
        return s
    }
}
