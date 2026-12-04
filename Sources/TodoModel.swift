import Foundation

// Tasks for the TASKS section, stored in ~/.config/ready-room/tasks.json. Everything here is plain values
// and rules (no AppKit or SwiftUI), so tests/run.sh can build and test it on its own. Named Todo* so it
// never collides with Swift's own `Task`.

enum TodoLimits {
    static let maxPinned = 5
    static let titleMax = 200
    static let notesMax = 10_000
}

enum TodoPriority: String, CaseIterable, Encodable {
    case none, low, medium, high

    var rank: Int {
        switch self {
        case .none: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        }
    }

    var letter: String {
        switch self {
        case .none: return ""
        case .low: return "L"
        case .medium: return "M"
        case .high: return "H"
        }
    }
}

/// A calendar day with no time or zone, written as "yyyy-MM-dd".
struct DayDate: Hashable, Comparable, Encodable {
    let year: Int
    let month: Int
    let day: Int

    init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var g = Calendar(identifier: .gregorian)
        g.timeZone = TimeZone(identifier: "UTC") ?? g.timeZone
        guard let date = g.date(from: DateComponents(year: y, month: m, day: d)),
              g.dateComponents([.year, .month, .day], from: date) == DateComponents(year: y, month: m, day: d) else { return nil }
        year = y
        month = m
        day = d
    }

    init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        year = c.year ?? 1970
        month = c.month ?? 1
        day = c.day ?? 1
    }

    var string: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// The start of this day in `calendar`'s time zone.
    func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date.distantPast
    }

    func adding(days: Int, calendar: Calendar = .current) -> DayDate {
        DayDate(calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? date(calendar: calendar), calendar: calendar)
    }

    static func < (a: DayDate, b: DayDate) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(string)
    }
}

enum DueStatus { case none, future, today, overdue }

struct TodoItem: Identifiable, Equatable, Encodable {
    var id: UUID
    var title: String
    var notes: String
    var priority: TodoPriority
    var due: DayDate?
    var pinned: Bool
    var done: Bool
    var created: Date
    var completed: Date?

    /// A short, stable label for the flyout header: the first four hex digits of the id.
    var code: String { String(id.uuidString.prefix(4)).uppercased() }

    func dueStatus(now: Date, calendar: Calendar = .current) -> DueStatus {
        guard let due else { return .none }
        let today = DayDate(now, calendar: calendar)
        if due == today { return .today }
        return due < today ? .overdue : .future
    }

    private enum Key: String, CodingKey { case id, title, notes, priority, due, pinned, done, created, completed }

    /// Writes every key, with null for an empty due date or completion, so the file is easy to edit by hand.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(id.uuidString, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(notes, forKey: .notes)
        try c.encode(priority, forKey: .priority)
        try c.encode(due, forKey: .due)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(done, forKey: .done)
        try c.encode(created, forKey: .created)
        try c.encode(completed, forKey: .completed)
    }
}

enum TodoSort: String, CaseIterable { case priority, due, created, title }

enum TodoDecodeError: Error { case notAnObject, noTasksArray }

struct TodoList: Equatable {
    let items: [TodoItem]

    init(items: [TodoItem] = []) { self.items = items }

    // MARK: Reading

    /// Open, pinned tasks in panel order, at most five.
    var panel: [TodoItem] {
        Array(items.filter { $0.pinned && !$0.done }.sorted(by: TodoList.panelOrder).prefix(TodoLimits.maxPinned))
    }

    private var openPinned: Int { items.filter { $0.pinned && !$0.done }.count }
    var pinnedCount: Int { min(openPinned, TodoLimits.maxPinned) }
    var canPin: Bool { openPinned < TodoLimits.maxPinned }
    var openCount: Int { items.filter { !$0.done }.count }

    func item(_ id: UUID) -> TodoItem? { items.first { $0.id == id } }

    /// The backlog: only open or only done tasks, sorted. Ties always fall back to oldest first.
    func sorted(by sort: TodoSort, ascending: Bool, done: Bool) -> [TodoItem] {
        items.filter { $0.done == done }.sorted { a, b in
            if let ordered = TodoList.compare(a, b, by: sort, ascending: ascending) { return ordered }
            return a.created < b.created
        }
    }

    /// nil when the two are equal on `sort`. Tasks with no due date stay last in either direction.
    private static func compare(_ a: TodoItem, _ b: TodoItem, by sort: TodoSort, ascending: Bool) -> Bool? {
        switch sort {
        case .priority:
            guard a.priority != b.priority else { return nil }
            return ascending ? a.priority.rank < b.priority.rank : a.priority.rank > b.priority.rank
        case .due:
            guard a.due != b.due else { return nil }
            guard let da = a.due else { return false }
            guard let db = b.due else { return true }
            return ascending ? da < db : da > db
        case .created:
            guard a.created != b.created else { return nil }
            return ascending ? a.created < b.created : a.created > b.created
        case .title:
            let r = a.title.localizedCaseInsensitiveCompare(b.title)
            guard r != .orderedSame else { return nil }
            return ascending ? r == .orderedAscending : r == .orderedDescending
        }
    }

    /// Highest priority first, then soonest due (no date last), then oldest.
    private static func panelOrder(_ a: TodoItem, _ b: TodoItem) -> Bool {
        if let p = compare(a, b, by: .priority, ascending: false) { return p }
        if let d = compare(a, b, by: .due, ascending: true) { return d }
        return a.created < b.created
    }

    // MARK: Changes (each returns a new list)

    /// nil if the title is blank. The new task is pinned when a panel slot is free.
    func adding(title: String, now: Date) -> (TodoList, TodoItem)? {
        guard let clean = TodoList.cleanTitle(title) else { return nil }
        let new = TodoItem(id: UUID(), title: clean, notes: "", priority: .none, due: nil,
                           pinned: canPin, done: false, created: now, completed: nil)
        return (TodoList(items: items + [new]), new)
    }

    /// Swaps in an edited task, keeping the old title if the new one is blank and the pin limit intact.
    func replacing(_ edited: TodoItem) -> TodoList {
        guard let old = item(edited.id) else { return self }
        var next = edited
        next.title = TodoList.cleanTitle(edited.title) ?? old.title
        next.notes = String(edited.notes.prefix(TodoLimits.notesMax))
        if next.done { next.pinned = false }
        if next.pinned && !(old.pinned && !old.done) && !canPin { next.pinned = false }
        return TodoList(items: items.map { $0.id == next.id ? next : $0 })
    }

    func pinning(_ id: UUID, _ pinned: Bool) -> TodoList {
        guard var t = item(id), !t.done, t.pinned != pinned else { return self }
        if pinned && !canPin { return self }
        t.pinned = pinned
        return TodoList(items: items.map { $0.id == id ? t : $0 })
    }

    func completing(_ id: UUID, now: Date) -> TodoList {
        guard var t = item(id) else { return self }
        t.done = true
        t.pinned = false
        t.completed = now
        return TodoList(items: items.map { $0.id == id ? t : $0 })
    }

    func reopening(_ id: UUID) -> TodoList {
        guard var t = item(id) else { return self }
        t.done = false
        t.completed = nil
        return TodoList(items: items.map { $0.id == id ? t : $0 })
    }

    func removing(_ id: UUID) -> TodoList { TodoList(items: items.filter { $0.id != id }) }

    /// The file changed on disk: take its version of everything except the task being edited,
    /// whose local copy wins as long as the file still has it.
    func merged(disk: TodoList, keeping editing: UUID?) -> TodoList {
        guard let editing, let mine = item(editing) else { return disk }
        return TodoList(items: disk.items.map { $0.id == editing ? mine : $0 })
    }

    // MARK: File format

    private struct FileBody: Encodable {
        let version: Int
        let tasks: [TodoItem]
    }

    func encode() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(FileBody(version: 1, tasks: items))
    }

    /// Reads a file leniently: one bad field never rejects the file. Invalid JSON, a root that isn't an
    /// object, or no "tasks" array throws, so the file is backed up rather than overwritten by the next save.
    static func decode(_ data: Data) throws -> TodoList {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TodoDecodeError.notAnObject
        }
        guard let tasks = root["tasks"] as? [Any] else { throw TodoDecodeError.noTasksArray }
        var seen = Set<UUID>()
        var out: [TodoItem] = []
        for raw in tasks {
            guard let row = raw as? [String: Any], let t = sanitize(row), !seen.contains(t.id) else { continue }
            seen.insert(t.id)
            out.append(t)
        }
        return TodoList(items: out)
    }

    private static func sanitize(_ row: [String: Any]) -> TodoItem? {
        guard let title = cleanTitle(row["title"] as? String ?? "") else { return nil }
        let iso = ISO8601DateFormatter()
        let done = row["done"] as? Bool ?? false
        return TodoItem(
            id: (row["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID(),
            title: title,
            notes: String((row["notes"] as? String ?? "").prefix(TodoLimits.notesMax)),
            priority: (row["priority"] as? String).flatMap(TodoPriority.init(rawValue:)) ?? .none,
            due: (row["due"] as? String).flatMap(DayDate.init(string:)),
            pinned: !done && (row["pinned"] as? Bool ?? false),
            done: done,
            created: (row["created"] as? String).flatMap(iso.date(from:)) ?? Date(),
            completed: done ? (row["completed"] as? String).flatMap(iso.date(from:)) : nil)
    }

    static func cleanTitle(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(TodoLimits.titleMax))
    }
}
