import Foundation

enum TodoLoad {
    case ok(TodoList)
    case missing
    /// The file wasn't JSON; it was moved aside to `backup` so nothing overwrites it.
    case corrupt(backup: URL)
}

/// Reads and writes tasks.json. Writes are atomic (temp file + rename), so a crash never leaves half a file.
struct TodoFile {
    let url: URL

    static let standard = TodoFile(url: FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/ready-room/tasks.json"))

    func load(now: Date = Date()) -> TodoLoad {
        guard let data = try? Data(contentsOf: url) else { return .missing }
        if let list = try? TodoList.decode(data) { return .ok(list) }
        let backup = backupURL(now: now)
        do {
            try FileManager.default.moveItem(at: url, to: backup)
        } catch {
            NSLog("Ready Room: couldn't back up unreadable %@: %@", url.path, error.localizedDescription)
        }
        return .corrupt(backup: backup)
    }

    func save(_ list: TodoList) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try list.encode().write(to: url, options: .atomic)
    }

    func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// tasks.json.bad-20261204-153000, with -2, -3 … if that name is taken.
    private func backupURL(now: Date) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let base = "\(url.lastPathComponent).bad-\(f.string(from: now))"
        let dir = url.deletingLastPathComponent()
        var candidate = dir.appendingPathComponent(base)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base)-\(n)")
            n += 1
        }
        return candidate
    }
}
