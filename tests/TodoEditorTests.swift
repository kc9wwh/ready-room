import Foundation

let editorTests: [(String, () throws -> Void)] = [
    ("testNewTaskCreatedOnFirstTitle", testNewTaskCreatedOnFirstTitle),
    ("testNewTaskNeverCreatedWhileBlank", testNewTaskNeverCreatedWhileBlank),
    ("testEditorKeepsTypedTitleWhileBlank", testEditorKeepsTypedTitleWhileBlank),
    ("testEditorPinLimit", testEditorPinLimit),
    ("testEditorDeleteNeedsTwoTaps", testEditorDeleteNeedsTwoTaps),
    ("testEditorDoneAndReopen", testEditorDoneAndReopen),
    ("testEditorKeepsChangesMadeElsewhere", testEditorKeepsChangesMadeElsewhere),
]

@MainActor func emptyStore() throws -> TodoStore { TodoStore(file: try tempFile(), debounce: 60) }

func testNewTaskCreatedOnFirstTitle() throws {
    try onMain {
        let store = try emptyStore()
        let editor = TodoEditor(store: store, item: nil)
        editor.update { $0.priority = .high }
        check(store.list.items.isEmpty, "created before a title")
        editor.update { $0.title = "S" }
        check(store.list.items.count == 1 && !editor.isNew, "not created on first title character")
        check(store.list.items.first?.priority == .high, "fields set before the title were lost on create")
        editor.update { $0.title = "Ship it" }
        check(store.list.items.count == 1, "created twice")
        let saved = store.list.items.first
        check(saved?.title == "Ship it" && saved?.priority == .high && saved?.pinned == true, "saved: \(String(describing: saved))")
        check(store.editing == saved?.id && editor.draft.id == saved?.id, "editing id not the new task")
    }
}

func testNewTaskNeverCreatedWhileBlank() throws {
    try onMain {
        let store = try emptyStore()
        let editor = TodoEditor(store: store, item: nil)
        editor.update { $0.title = "   " }
        editor.update { $0.notes = "notes" }
        check(store.list.items.isEmpty && editor.isNew, "blank new task was created")
    }
}

func testEditorKeepsTypedTitleWhileBlank() throws {
    try onMain {
        let store = try emptyStore()
        store.apply { _ in TodoList(items: [item(1, "Old")]) }
        let editor = TodoEditor(store: store, item: store.list.item(uuid(1)))
        editor.update { $0.title = "" }
        check(editor.draft.title == "", "field snapped back while retyping")
        check(store.list.item(uuid(1))?.title == "Old", "blank title saved")
        editor.update { $0.title = "New" }
        check(store.list.item(uuid(1))?.title == "New", "retyped title not saved")
    }
}

func testEditorPinLimit() throws {
    try onMain {
        let store = try emptyStore()
        store.apply { _ in TodoList(items: (1...5).map { item($0, "t\($0)", pinned: true) } + [item(6, "six")]) }
        let editor = TodoEditor(store: store, item: store.list.item(uuid(6)))
        check(!editor.canPin, "canPin with the panel full")
        editor.togglePin()
        check(!editor.draft.pinned && store.list.item(uuid(6))?.pinned == false, "pinned a 6th")
        let fresh = TodoEditor(store: store, item: nil)
        check(!fresh.draft.pinned, "new task starts pinned with the panel full")
    }
}

func testEditorDeleteNeedsTwoTaps() throws {
    try onMain {
        let store = try emptyStore()
        store.apply { _ in TodoList(items: [item(1, "one")]) }
        let editor = TodoEditor(store: store, item: store.list.item(uuid(1)))
        check(!editor.delete() && editor.deleteArmed, "first tap deleted or didn't arm")
        check(store.list.items.count == 1, "deleted on first tap")
        check(editor.delete(), "second tap didn't delete")
        check(store.list.items.isEmpty, "task still there")
    }
}

func testEditorDoneAndReopen() throws {
    try onMain {
        let store = try emptyStore()
        store.apply { _ in TodoList(items: [item(1, "one", pinned: true)]) }
        let editor = TodoEditor(store: store, item: store.list.item(uuid(1)))
        editor.toggleDone()
        check(editor.draft.done && store.list.item(uuid(1))?.done == true, "not done")
        editor.toggleDone()
        check(!editor.draft.done && store.list.item(uuid(1))?.done == false, "not reopened")
    }
}

func testEditorKeepsChangesMadeElsewhere() throws {
    try onMain {
        let store = try emptyStore()
        store.apply { _ in TodoList(items: [item(1, "one", pinned: true), item(2, "two")]) }
        let editor = TodoEditor(store: store, item: store.list.item(uuid(1)))
        // Marked done from the panel's priority pill while the detail is open, then a note is typed.
        store.apply { $0.completing(uuid(1), now: at(2026, 12, 4)) }
        editor.update { $0.notes = "x" }
        let saved = store.list.item(uuid(1))
        check(saved?.done == true && saved?.pinned == false, "editor undid a completion: \(String(describing: saved))")
        check(saved?.notes == "x", "note not saved")
        check(editor.draft.done, "editor shows the task as open")

        let other = TodoEditor(store: store, item: store.list.item(uuid(2)))
        store.apply { $0.pinning(uuid(2), true) }
        other.update { $0.priority = .high }
        check(store.list.item(uuid(2))?.pinned == true, "editor undid a pin from the backlog")
    }
}
