import Foundation

/// Every card, and the number the next mission's id takes.
struct MissionFile: Codable, Equatable {
    var nextNumber: Int
    var missions: [AwayMission]

    static let empty = MissionFile(nextNumber: 1, missions: [])
}

/// `~/.config/ready-room/missions.json`, written on every change so cards survive a restart.
struct MissionStore {
    static let standard = MissionStore(url: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/ready-room/missions.json"))

    let url: URL

    /// A missing file is no cards. A file that won't read (a hand edit, a crash mid-write) is kept as
    /// `missions.json.bad` and counts as no cards, so Ready Room still starts.
    func load() -> MissionFile {
        guard let data = try? Data(contentsOf: url) else { return .empty }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let file = try? decoder.decode(MissionFile.self, from: data) { return file }
        let bad = URL(fileURLWithPath: url.path + ".bad")
        try? FileManager.default.removeItem(at: bad)
        try? FileManager.default.moveItem(at: url, to: bad)
        return .empty
    }

    func save(_ file: MissionFile) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(file).write(to: url, options: .atomic)
    }

    /// At launch: missions that were running, queued or waiting lost their processes, so they're interrupted.
    static func restarted(_ file: MissionFile) -> MissionFile {
        var out = file
        out.missions = file.missions.map { m in
            guard m.status.isLive else { return m }
            var copy = m
            copy.status = .interrupted
            return copy
        }
        return out
    }
}
