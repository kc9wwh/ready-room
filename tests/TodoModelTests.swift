import Foundation

let modelTests: [(String, () throws -> Void)] = [
    ("testRoundTrip", testRoundTrip),
    ("testDecodeSanitizes", testDecodeSanitizes),
    ("testDecodeRejectsNonJSON", testDecodeRejectsNonJSON),
    ("testPanelOrder", testPanelOrder),
    ("testPinLimit", testPinLimit),
    ("testAddingAutoPins", testAddingAutoPins),
    ("testSorts", testSorts),
    ("testCompleteReopen", testCompleteReopen),
    ("testReplacingKeepsTitleWhenBlank", testReplacingKeepsTitleWhenBlank),
    ("testRemoving", testRemoving),
    ("testMerge", testMerge),
    ("testDueStatus", testDueStatus),
    ("testCode", testCode),
]

func testRoundTrip() throws {
    var a = item(1, "Ship FR", priority: .high, due: "2026-12-08", pinned: true)
    a.notes = "line one\nline two"
    var b = item(2, "Review PR", priority: .low, done: true)
    b.completed = at(2026, 12, 3)
    let list = TodoList(items: [a, b, item(3, "Call vendor")])
    let data = try list.encode()
    let text = String(decoding: data, as: UTF8.self)
    check(text.contains("\"version\" : 1"), "version missing: \(text)")
    check(text.contains("\"due\" : \"2026-12-08\""), "due not a day string")
    let back = try TodoList.decode(data)
    check(back == list, "round trip differs:\n\(back)\nvs\n\(list)")
}

func testDecodeSanitizes() throws {
    func json(_ id: Int, _ title: String, priority: String = "low", due: String = "null") -> String {
        """
        {"id":"\(uuid(id).uuidString)","title":"\(title)","notes":"","priority":"\(priority)","due":\(due),
         "pinned":true,"done":false,"created":"2026-12-01T15:0\(id % 10):00Z","completed":null}
        """
    }
    let long = String(repeating: "x", count: 250)
    let rows = [
        json(1, "one"), json(2, "two"), json(3, "three"), json(4, "four"),
        json(5, "five", due: #""12/8""#),
        json(6, "six", priority: "urgent"),
        json(7, long),
        json(8, "   "),
        json(1, "duplicate of one"),
    ]
    let data = Data("{\"version\":1,\"tasks\":[\(rows.joined(separator: ","))]}".utf8)
    let list = try TodoList.decode(data)
    check(list.items.count == 7, "expected 7 items, got \(list.items.count)")
    check(!list.items.contains { $0.title.trimmingCharacters(in: .whitespaces).isEmpty }, "blank title kept")
    check(list.items.first { $0.id == uuid(1) }?.title == "one", "first duplicate not kept")
    check(list.items.first { $0.id == uuid(5) } != nil, "task with bad due dropped")
    check(list.items.first { $0.id == uuid(5) }?.due == nil, "bad due not nulled")
    check(list.items.first { $0.id == uuid(1) }?.priority == .low, "valid priority lost")
    check(list.items.first { $0.id == uuid(6) }?.priority == TodoPriority.none, "unknown priority not .none")
    check(list.items.first { $0.id == uuid(7) }?.title.count == 200, "title not truncated to 200")
    check(list.panel.count == 5, "panel shows \(list.panel.count), not 5")
    check(list.pinnedCount == 5, "pinnedCount \(list.pinnedCount), not clamped to 5")
}

func testDecodeRejectsNonJSON() {
    var threw = false
    do { _ = try TodoList.decode(Data("{nope".utf8)) } catch { threw = true }
    check(threw, "invalid JSON did not throw")
    threw = false
    do { _ = try TodoList.decode(Data("[1,2]".utf8)) } catch { threw = true }
    check(threw, "non-object root did not throw")
    threw = false
    do { _ = try TodoList.decode(Data(#"{"version":1,"task":[{"title":"typo"}]}"#.utf8)) } catch { threw = true }
    check(threw, "a file with no tasks array loaded as empty (the next save would overwrite it)")
    let empty = try? TodoList.decode(Data(#"{"version":1,"tasks":[]}"#.utf8))
    check(empty?.items.isEmpty == true, "an empty tasks array should load")
}

func testPanelOrder() {
    let list = TodoList(items: [
        item(1, "none", pinned: true),
        item(2, "medium dec1", priority: .medium, due: "2026-12-01", pinned: true),
        item(3, "high nil", priority: .high, pinned: true),
        item(4, "high dec5", priority: .high, due: "2026-12-05", pinned: true),
        item(5, "unpinned high", priority: .high),
        item(6, "done high", priority: .high, pinned: true, done: true),
    ])
    check(ids(list.panel) == [4, 3, 2, 1], "panel order \(ids(list.panel))")
}

func testPinLimit() {
    let five = (1...5).map { item($0, "t\($0)", pinned: true) }
    let list = TodoList(items: five + [item(6, "six")])
    check(!list.canPin, "canPin with 5 pinned")
    check(list.pinning(uuid(6), true) == list, "pinned a 6th")
    let unpinned = list.pinning(uuid(1), false)
    check(unpinned.canPin && unpinned.pinnedCount == 4, "unpin didn't free a slot")
    guard let (added, new) = list.adding(title: "seven", now: at(2026, 12, 4)) else { return check(false, "adding failed") }
    check(!new.pinned, "new task pinned past the limit")
    check(added.items.count == 7, "new task not added")
}

func testAddingAutoPins() {
    let list = TodoList(items: [item(1, "one", pinned: true)])
    guard let (added, new) = list.adding(title: "  two  ", now: at(2026, 12, 4)) else { return check(false, "adding failed") }
    check(new.pinned, "new task not pinned with free slots")
    check(new.title == "two", "title not trimmed: '\(new.title)'")
    check(new.created == at(2026, 12, 4), "created not now")
    check(added.items.last == new, "not appended")
    check(list.adding(title: "   ", now: Date()) == nil, "blank title added")
}

func testSorts() {
    let list = TodoList(items: [
        item(1, "banana", priority: .low, due: "2026-12-09", created: at(2026, 12, 1, 9)),
        item(2, "apple", priority: .high, created: at(2026, 12, 1, 10)),
        item(3, "Cherry", priority: .medium, due: "2026-12-02", created: at(2026, 12, 1, 8)),
        item(4, "date", priority: .high, due: "2026-12-05", created: at(2026, 12, 1, 11)),
        item(5, "elder", done: true),
    ])
    func order(_ s: TodoSort, _ asc: Bool) -> [Int] { ids(list.sorted(by: s, ascending: asc, done: false)) }
    check(order(.priority, false) == [2, 4, 3, 1], "priority desc \(order(.priority, false))")
    check(order(.priority, true) == [1, 3, 2, 4], "priority asc \(order(.priority, true))")
    check(order(.due, true) == [3, 4, 1, 2], "due asc \(order(.due, true))")
    check(order(.due, false) == [1, 4, 3, 2], "due desc \(order(.due, false))")
    check(order(.created, true) == [3, 1, 2, 4], "created asc \(order(.created, true))")
    check(order(.created, false) == [4, 2, 1, 3], "created desc \(order(.created, false))")
    check(order(.title, true) == [2, 1, 3, 4], "title asc \(order(.title, true))")
    check(order(.title, false) == [4, 3, 1, 2], "title desc \(order(.title, false))")
    check(ids(list.sorted(by: .priority, ascending: false, done: true)) == [5], "done filter")
}

func testCompleteReopen() {
    let list = TodoList(items: [item(1, "one", pinned: true)])
    let done = list.completing(uuid(1), now: at(2026, 12, 4))
    let d = done.items[0]
    check(d.done && !d.pinned && d.completed == at(2026, 12, 4), "completing: \(d)")
    check(done.panel.isEmpty, "done task still on panel")
    let open = done.reopening(uuid(1)).items[0]
    check(!open.done && open.completed == nil && !open.pinned, "reopening: \(open)")
}

func testReplacingKeepsTitleWhenBlank() {
    let list = TodoList(items: [item(1, "one")])
    var edited = list.items[0]
    edited.title = "  "
    edited.notes = "new notes"
    let out = list.replacing(edited).items[0]
    check(out.title == "one", "blank title replaced the old one")
    check(out.notes == "new notes", "notes not replaced")
    edited.notes = String(repeating: "n", count: 10_050)
    check(list.replacing(edited).items[0].notes.count == 10_000, "notes not capped")
    var other = item(9, "not in list")
    other.notes = "x"
    check(list.replacing(other) == list, "replacing unknown id changed the list")
}

func testRemoving() {
    let list = TodoList(items: [item(1, "one"), item(2, "two")])
    check(ids(list.removing(uuid(1)).items) == [2], "remove")
}

func testMerge() {
    let local = TodoList(items: [item(1, "A"), item(2, "B local"), item(3, "C")])
    let disk = TodoList(items: [item(1, "A disk"), item(2, "B disk"), item(4, "D new")])
    let merged = local.merged(disk: disk, keeping: uuid(2))
    check(ids(merged.items) == [1, 2, 4], "merged ids \(ids(merged.items))")
    check(merged.items[0].title == "A disk", "disk didn't win for A")
    check(merged.items[1].title == "B local", "local didn't win for the edited task")
    let gone = local.merged(disk: disk, keeping: uuid(3))
    check(!gone.items.contains { $0.id == uuid(3) }, "edited task deleted on disk came back")
    check(local.merged(disk: disk, keeping: nil) == disk, "no editing: disk should win entirely")
}

func testDueStatus() {
    let today = item(1, "t", due: "2026-12-04")
    check(today.dueStatus(now: at(2026, 12, 4, 23, 59), calendar: chicago) == .today, "today")
    check(today.dueStatus(now: at(2026, 12, 5, 0, 1), calendar: chicago) == .overdue, "overdue after midnight")
    check(item(2, "t", due: "2026-12-05").dueStatus(now: at(2026, 12, 4), calendar: chicago) == .future, "future")
    check(item(3, "t").dueStatus(now: at(2026, 12, 4), calendar: chicago) == DueStatus.none, "none")
}

func testCode() {
    let t = TodoItem(id: UUID(uuidString: "3f2a9c00-0000-0000-0000-000000000000")!, title: "x", notes: "",
                     priority: .none, due: nil, pinned: false, done: false, created: Date(), completed: nil)
    check(t.code == "3F2A", "code \(t.code)")
}
