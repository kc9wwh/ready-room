import Foundation

/// Edits one task in the flyout. Every change is written to the store as it's made; a new task is created
/// the moment its title stops being blank, and never if it stays blank.
@MainActor
final class TodoEditor: ObservableObject {
    @Published private(set) var draft: TodoItem
    @Published private(set) var isNew: Bool
    /// The first DELETE tap arms it for 3 seconds; the second deletes.
    @Published private(set) var deleteArmed = false

    private let store: TodoStore
    private var disarm: DispatchWorkItem?

    init(store: TodoStore, item: TodoItem?) {
        self.store = store
        if let item {
            draft = item
            isNew = false
        } else {
            draft = TodoItem(id: UUID(), title: "", notes: "", priority: .none, due: nil,
                             pinned: store.list.canPin, done: false, created: Date(), completed: nil)
            isNew = true
        }
    }

    var canPin: Bool { draft.pinned || store.list.canPin }

    func update(_ change: (inout TodoItem) -> Void) {
        var next = draft
        change(&next)
        next.title = String(next.title.prefix(TodoLimits.titleMax))
        next.notes = String(next.notes.prefix(TodoLimits.notesMax))
        draft = next
        isNew ? createIfTitled() : save()
    }

    func togglePin() { update { $0.pinned.toggle() } }

    func toggleDone() {
        guard !isNew else { return }
        let id = draft.id
        store.apply { draft.done ? $0.reopening(id) : $0.completing(id, now: Date()) }
        if let saved = store.list.item(id) { draft = saved }
    }

    /// Returns true once the task is gone.
    func delete() -> Bool {
        guard !isNew else { return false }
        guard deleteArmed else {
            deleteArmed = true
            let work = DispatchWorkItem { [weak self] in self?.deleteArmed = false }
            disarm = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
            return false
        }
        disarm?.cancel()
        let id = draft.id
        store.apply { $0.removing(id) }
        return true
    }

    private func save() {
        let edited = draft
        store.apply { $0.replacing(edited) }
        // The store may refuse a pin past the limit; show what it kept. The title is left as typed,
        // so clearing it to retype doesn't snap the old one back.
        if let saved = store.list.item(edited.id), saved.pinned != draft.pinned { draft.pinned = saved.pinned }
    }

    private func createIfTitled() {
        let base = draft
        var createdID: UUID?
        store.apply { list in
            guard let (added, item) = list.adding(title: base.title, now: base.created) else { return list }
            createdID = item.id
            var full = base
            full.id = item.id
            full.pinned = item.pinned && base.pinned
            return added.replacing(full)
        }
        guard let id = createdID else { return }
        draft.id = id
        draft.pinned = store.list.item(id)?.pinned ?? false
        store.editing = id
        isNew = false
    }
}
