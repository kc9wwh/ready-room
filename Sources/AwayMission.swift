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

extension MissionLink {
    /// A pill's text: the label's first word, whole, in capitals. "Pre-filled GitHub issue" is "PRE-FILLED".
    var shortLabel: String {
        let word = label.split(whereSeparator: \.isWhitespace)
            .map { $0.filter { $0.isLetter || $0.isNumber || $0 == "-" } }
            .first { !$0.isEmpty }
        return word.map { String($0).uppercased() } ?? "LINK"
    }
}

/// What a mission reports when it's done: a one-line summary, its links, and the calls it made on its own.
struct MissionResult: Codable, Equatable {
    let summary: String
    let links: [MissionLink]
    let assumptions: [String]
}

/// An away team's leader: a natural name and a bundled voice id (nil means Dax's voice).
struct TeamLeader: Codable, Equatable {
    let name: String
    let voice: String?

    var firstName: String {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
    }
}

enum DebriefSpeaker: String, Codable {
    case josh, leader
}

struct DebriefLine: Codable, Equatable {
    let speaker: DebriefSpeaker
    let text: String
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
    var leader: TeamLeader? = nil
    /// Indices of `result.assumptions` Josh has ticked off.
    var checked: [Int] = []
    /// Last 20 spoken debrief exchanges on this mission.
    var debrief: [DebriefLine] = []

    enum CodingKeys: String, CodingKey {
        case id, title, description, brief, folder, sessionID, status, started, finished, result, error, seen, reported, held, leader, checked, debrief
    }
}

extension AwayMission {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decode(String.self, forKey: .description)
        brief = try c.decode(String.self, forKey: .brief)
        folder = try c.decode(String.self, forKey: .folder)
        sessionID = try c.decodeIfPresent(String.self, forKey: .sessionID)
        status = try c.decode(AwayStatus.self, forKey: .status)
        started = try c.decode(Date.self, forKey: .started)
        finished = try c.decodeIfPresent(Date.self, forKey: .finished)
        result = try c.decodeIfPresent(MissionResult.self, forKey: .result)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        seen = try c.decode(Bool.self, forKey: .seen)
        reported = try c.decode(Bool.self, forKey: .reported)
        held = try c.decode([String].self, forKey: .held)
        leader = try c.decodeIfPresent(TeamLeader.self, forKey: .leader)
        checked = try c.decodeIfPresent([Int].self, forKey: .checked) ?? []
        debrief = try c.decodeIfPresent([DebriefLine].self, forKey: .debrief) ?? []
    }
}

extension AwayMission {
    /// Waiting for Josh's approval, or finished or failed and not clicked yet: its chip blinks.
    var wantsJosh: Bool { status == .waiting || ((status == .done || status == .fault) && !seen) }

    /// Which cards MISSIONS keeps when they don't all fit: ones that want Josh, then live ones, then the rest.
    var keepRank: Int { wantsJosh ? 2 : status.isLive ? 1 : 0 }

    /// The card's second row: what was asked, or once it's done, what came back.
    var secondLine: String {
        guard status == .done, let summary = result?.summary.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty
        else { return description }
        return summary
    }

    static let debriefLimit = 20
    static let debriefLabel = "DEBRIEF"

    static func trimmed(_ lines: [DebriefLine]) -> [DebriefLine] {
        Array(lines.suffix(debriefLimit))
    }

    /// Unticked assumptions remaining on the current result, ignoring stale tick indices.
    var flagsLeft: Int {
        let count = result?.assumptions.count ?? 0
        guard count > 0 else { return 0 }
        let ticked = Set(checked.filter { (0..<count).contains($0) })
        return count - ticked.count
    }
}

/// Which cards fit in MISSIONS.
enum CardFit {
    /// Rows to show in `height`: the highest rank first and the newest first within a rank, as many as fit.
    /// Shown rows keep their order on screen.
    static func shown(heights: [CGFloat], ranks: [Int], in height: CGFloat, spacing: CGFloat) -> [Bool] {
        var shown = Array(repeating: false, count: heights.count)
        var used: CGFloat = 0
        let order = heights.indices.sorted { ranks[$0] != ranks[$1] ? ranks[$0] > ranks[$1] : $0 > $1 }
        for i in order {
            let next = used + heights[i] + (used > 0 ? spacing : 0)
            guard next <= height + 0.5 else { continue }
            shown[i] = true
            used = next
        }
        return shown
    }
}

/// The day's stardate, TNG era carried on: 41000 opened 1987, 1000 to a year, the day a fraction of that. So
/// December 7, 2026 is 80931.5 — the same scale the fan calculators give for today.
enum Stardate {
    static func string(on date: Date, calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: date)
        let day = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let days = calendar.range(of: .day, in: .year, for: date)?.count ?? 365
        return String(format: "%.1f", 41000.0 + Double(year - 1987) * 1000 + Double(day - 1) / Double(days) * 1000)
    }
}

/// Missions live in day folders, `<root>/YYYY/MM/dd/`: one shared day folder, a scratch folder per mission inside
/// it, and each team's md brief beside them. Collisions get `-2`, `-3`, ….
enum MissionFolder {
    static let slugLimit = 40
    /// The md brief's short description stays brief: about one card row's worth.
    static let briefSlugLimit = 24
    static let commanderSlugLimit = 20

    /// `<root>/YYYY/MM/dd`, the folder every mission of that day shares.
    static func day(root: String, on date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%@/%04d/%02d/%02d", root, c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    /// `<root>/YYYY/MM/dd/<slug>`, with `-2`, `-3`, … when that's taken.
    static func path(root: String, title: String, on date: Date, calendar: Calendar = .current,
                     exists: (String) -> Bool) -> String {
        let base = "\(day(root: root, on: date, calendar: calendar))/\(slug(title))"
        var candidate = base
        var n = 2
        while exists(candidate) {
            candidate = "\(base)-\(n)"
            n += 1
        }
        return candidate
    }

    /// The md brief a team writes what it makes for Josh to: `<day>/<stardate>-<commander>-<short>.md`.
    /// `taken` says a path belongs to another mission (it exists and isn't this one's), so same-day runs get
    /// `-2`, `-3`, … while a mission's reruns keep finding the file it already wrote.
    static func briefFile(root: String, title: String, commander: String?, on date: Date,
                          calendar: Calendar = .current, taken: (String) -> Bool = { _ in false }) -> String {
        let folder = day(root: root, on: date, calendar: calendar)
        let base = "\(folder)/\(Stardate.string(on: date, calendar: calendar))-\(briefCommander(commander))-\(briefSlug(title))"
        var candidate = base + ".md"
        var n = 2
        while taken(candidate) {
            candidate = "\(base)-\(n).md"
            n += 1
        }
        return candidate
    }

    /// The commander's slug for the brief's name: their full name, or DAX when there's no leader.
    static func briefCommander(_ name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return "dax" }
        return cut(slug(trimmed), at: commanderSlugLimit)
    }

    /// A short slug for the brief's name, cut at a word boundary when it can be.
    static func briefSlug(_ title: String) -> String {
        let full = slug(title)
        guard full.count > briefSlugLimit else { return full }
        let head = String(full.prefix(briefSlugLimit))
        if let dash = head.lastIndex(of: "-"), head.distance(from: head.startIndex, to: dash) >= 12 {
            return String(head[..<dash])
        }
        return head.hasSuffix("-") ? String(head.dropLast()) : head
    }

    private static func cut(_ text: String, at limit: Int) -> String {
        guard text.count > limit else { return text }
        let head = String(text.prefix(limit))
        return head.hasSuffix("-") ? String(head.dropLast()) : head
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

extension MissionResult {
    static let blockTag = "mission-result"

    /// The last fenced block tagged `mission-result` whose JSON reads, else nil.
    static func block(in reply: String) -> MissionResult? {
        split(reply).blocks.reversed().lazy.compactMap(decode).first
    }

    /// The last fenced block tagged `mission-result` in her final reply. Without one, or when its JSON won't
    /// read, the summary is the reply's last line (any result block left out) and there are no links.
    static func parse(_ reply: String) -> MissionResult {
        let (blocks, rest) = split(reply)
        if let json = blocks.last, let r = decode(json) { return r }
        let last = rest.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
        return MissionResult(summary: last ?? "Finished.", links: [], assumptions: [])
    }

    /// The bodies of the result blocks, and the reply without them. An unclosed block runs to the end.
    private static func split(_ reply: String) -> (blocks: [String], rest: String) {
        var blocks: [String] = []
        var rest: [Substring] = []
        var current: [Substring]?
        for line in reply.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if current == nil, t == "```" + blockTag {
                current = []
            } else if let body = current, t == "```" {
                blocks.append(body.joined(separator: "\n"))
                current = nil
            } else if current != nil {
                current?.append(line)
            } else {
                rest.append(line)
            }
        }
        return (blocks, rest.joined(separator: "\n"))
    }

    private struct Wire: Decodable {
        let summary: String
        let links: [MissionLink]?
        let assumptions: [String]?
    }

    private static func decode(_ json: String) -> MissionResult? {
        guard let w = try? JSONDecoder().decode(Wire.self, from: Data(json.utf8)) else { return nil }
        return MissionResult(summary: w.summary, links: w.links ?? [], assumptions: w.assumptions ?? [])
    }
}
