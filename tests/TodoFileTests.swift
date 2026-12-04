import Foundation

let fileTests: [(String, () throws -> Void)] = [
    ("testMissingFileLoadsEmpty", testMissingFileLoadsEmpty),
    ("testSaveLoadRoundTrip", testSaveLoadRoundTrip),
    ("testCorruptFileIsBackedUp", testCorruptFileIsBackedUp),
    ("testFlushWritesPendingImmediately", testFlushWritesPendingImmediately),
    ("testSaveClearsWarning", testSaveClearsWarning),
    ("testReloadMergesExternalEdit", testReloadMergesExternalEdit),
]

/// A fresh, empty directory per test, so tests never touch the real ~/.config.
func tempFile() throws -> TodoFile {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("todo-tests-\(UUID().uuidString)", isDirectory: true)
    return TodoFile(url: dir.appendingPathComponent("tasks.json"))
}

/// The store is main-actor bound; the test runner runs on the main thread.
func onMain<T>(_ body: @MainActor () throws -> T) rethrows -> T { try MainActor.assumeIsolated(body) }

func testMissingFileLoadsEmpty() throws {
    let file = try tempFile()
    guard case .missing = file.load() else { return check(false, "missing file not reported as missing") }
    onMain {
        let store = TodoStore(file: file)
        check(store.list.items.isEmpty, "store not empty")
        check(store.warning == nil, "warning for a missing file")
    }
    check(!FileManager.default.fileExists(atPath: file.url.path), "file written before any change")
}

func testSaveLoadRoundTrip() throws {
    let file = try tempFile()
    let list = TodoList(items: [item(1, "one", priority: .high, due: "2026-12-08", pinned: true), item(2, "two")])
    try file.save(list)
    guard case .ok(let back) = file.load() else { return check(false, "saved file didn't load") }
    check(back == list, "round trip differs")
}

func testCorruptFileIsBackedUp() throws {
    let file = try tempFile()
    try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{nope".utf8).write(to: file.url)
    guard case .corrupt(let backup) = file.load(now: at(2026, 12, 4, 15, 30)) else { return check(false, "corrupt file not reported") }
    check(backup.lastPathComponent.hasPrefix("tasks.json.bad-"), "backup name \(backup.lastPathComponent)")
    check((try? Data(contentsOf: backup)) == Data("{nope".utf8), "backup doesn't hold the original bytes")
    check(!FileManager.default.fileExists(atPath: file.url.path), "corrupt original still in place")

    try Data("{nope".utf8).write(to: file.url)
    onMain {
        let store = TodoStore(file: file)
        check(store.warning == "TASKS FILE UNREADABLE · BACKED UP", "warning \(String(describing: store.warning))")
        check(store.list.items.isEmpty, "corrupt file produced tasks")
    }
}

func testFlushWritesPendingImmediately() throws {
    let file = try tempFile()
    onMain {
        let store = TodoStore(file: file, debounce: 60)
        store.apply { $0.adding(title: "x", now: at(2026, 12, 4))?.0 ?? $0 }
        check(store.hasPendingSave, "no pending save after a change")
        check(!FileManager.default.fileExists(atPath: file.url.path), "saved before the debounce")
        store.flush()
        check(!store.hasPendingSave, "still pending after flush")
    }
    guard case .ok(let disk) = file.load() else { return check(false, "flush wrote nothing readable") }
    check(disk.items.map(\.title) == ["x"], "disk has \(disk.items.map(\.title))")
}

func testSaveClearsWarning() throws {
    let file = try tempFile()
    try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{nope".utf8).write(to: file.url)
    onMain {
        let store = TodoStore(file: file, debounce: 60)
        store.apply { $0.adding(title: "x", now: at(2026, 12, 4))?.0 ?? $0 }
        store.flush()
        check(store.warning == nil, "warning survived a successful save")
    }
}

func testReloadMergesExternalEdit() throws {
    let file = try tempFile()
    try file.save(TodoList(items: [item(1, "A"), item(2, "B")]))
    try onMain {
        let store = TodoStore(file: file, debounce: 60)
        store.editing = uuid(2)
        store.apply { list in
            var b = list.item(uuid(2))!
            b.notes = "local edit"
            return list.replacing(b)
        }
        try file.save(TodoList(items: [item(1, "A from disk"), item(2, "B")]))
        let later = Date().addingTimeInterval(5)
        try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: file.url.path)
        store.reloadIfChanged()
        check(store.list.item(uuid(1))?.title == "A from disk", "external edit to A lost")
        check(store.list.item(uuid(2))?.notes == "local edit", "in-flight edit to B lost")
        check(store.hasPendingSave, "pending save dropped by reload")
        store.flush()
    }
    guard case .ok(let disk) = file.load() else { return check(false, "unreadable after flush") }
    check(disk.item(uuid(1))?.title == "A from disk" && disk.item(uuid(2))?.notes == "local edit", "disk lost a change")
}
