import Foundation

/// The one ongoing conversation COMMS resumes with `claude --resume`.
struct DaxSession: Codable, Equatable {
    let id: String
    /// When the conversation began; with `newSessionDaily`, a new day starts a new one.
    let started: Date
    /// Claude Code keeps sessions per project folder, so one can only be resumed from where it began.
    let workdir: String

    private enum CodingKeys: String, CodingKey {
        case id = "sessionId", started, workdir
    }
}

/// `~/.config/ready-room/dax-session.json`. "New Conversation" deletes it.
struct DaxSessionStore {
    static let standard = DaxSessionStore(url: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/ready-room/dax-session.json"))

    let url: URL

    func load() -> DaxSession? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let s = try? decoder.decode(DaxSession.self, from: data),
              !s.id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return s
    }

    /// The session to resume now, or nil to start a new one.
    func current(now: Date, daily: Bool, workdir: String, calendar: Calendar = .current) -> String? {
        guard let s = load(), s.workdir == workdir else { return nil }
        if daily && !calendar.isDate(s.started, inSameDayAs: now) { return nil }
        return s.id
    }

    func save(_ session: DaxSession) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(session).write(to: url, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
