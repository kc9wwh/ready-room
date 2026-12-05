import Foundation

// Away missions: long requests Dax sends off to run on their own, each a background `claude -p` run with a card in
// the side panel's MISSIONS section. Spec: docs/superpowers/specs/2026-12-05-away-missions-design.md.

/// Where a mission stands. Queued, running and waiting are live; the rest have finished, one way or another.
enum AwayStatus: String, Codable, CaseIterable {
    case queued, running, waiting, done, fault, ended, interrupted

    /// The card's chip.
    var code: String {
        switch self {
        case .queued: return "QUEUED"
        case .running: return "ACT"
        case .waiting: return "WAIT"
        case .done: return "DONE"
        case .fault: return "FAULT"
        case .ended: return "ENDED"
        case .interrupted: return "INT"
        }
    }

    var isLive: Bool {
        switch self {
        case .queued, .running, .waiting: return true
        case .done, .fault, .ended, .interrupted: return false
        }
    }
}

/// One thing a finished mission hands back: a URL (a pre-filled create-issue link) or an absolute path.
struct MissionLink: Codable, Equatable {
    let label: String
    let target: String
}

/// What a mission reports when it's done: a one-line summary, its links, and the calls it made on its own.
struct MissionResult: Codable, Equatable {
    let summary: String
    let links: [MissionLink]
    let assumptions: [String]
}

/// One card.
struct AwayMission: Codable, Equatable, Identifiable {
    /// "M1", "M2", …, never reused.
    let id: String
    let title: String
    let description: String
    /// Dax's full instructions to the away team.
    let brief: String
    /// Where it saves what it writes.
    let folder: String
    var sessionID: String?
    var status: AwayStatus
    let started: Date
    var finished: Date?
    var result: MissionResult?
    var error: String?
    /// Josh has clicked it since it last finished.
    var seen: Bool
    /// Dax has been told it finished.
    var reported: Bool
    /// What Dax asked to tell it while it was running, sent when the current run ends.
    var held: [String]
}

/// `<root>/<yyyy-MM-dd>-<slug>`, with `-2`, `-3`, … when that's taken.
enum MissionFolder {
    static let slugLimit = 40

    static func path(root: String, title: String, on date: Date, exists: (String) -> Bool) -> String {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let base = "\(root)/\(day.string(from: date))-\(slug(title))"
        var candidate = base
        var n = 2
        while exists(candidate) {
            candidate = "\(base)-\(n)"
            n += 1
        }
        return candidate
    }

    /// Lowercase ASCII letters and digits; any other run of characters becomes one dash.
    static func slug(_ title: String) -> String {
        var out = ""
        var dash = false
        for c in title.lowercased().unicodeScalars {
            if ("a"..."z").contains(c) || ("0"..."9").contains(c) {
                if dash && !out.isEmpty { out.append("-") }
                out.unicodeScalars.append(c)
                dash = false
            } else {
                dash = true
            }
        }
        let cut = String(out.prefix(slugLimit))
        let trimmed = cut.hasSuffix("-") ? String(cut.dropLast()) : cut
        return trimmed.isEmpty ? "mission" : trimmed
    }
}
