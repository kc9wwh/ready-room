import Combine
import Foundation

/// The live task list. Changes publish at once and reach the file after `debounce` seconds of quiet,
/// or at once on `flush()` (when the flyout closes and when the app quits).
@MainActor
final class TodoStore: ObservableObject {
    static let unreadableWarning = "TASKS FILE UNREADABLE · BACKED UP"
    static let unsavedWarning = "TASKS NOT SAVED · CHECK ~/.config/ready-room"

    @Published private(set) var list = TodoList()
    @Published private(set) var warning: String?
    /// The task open in the flyout. A reload from disk never overwrites it.
    var editing: UUID?

    private let file: TodoFile
    private let debounce: TimeInterval
    private var saveTimer: Timer?
    private var dirty = false
    private var stamp: Date?

    var hasPendingSave: Bool { dirty }

    init(file: TodoFile, debounce: TimeInterval = 0.5) {
        self.file = file
        self.debounce = debounce
        absorb(file.load(), merge: false)
        stamp = file.modificationDate()
    }

    func apply(_ change: (TodoList) -> TodoList) {
        let next = change(list)
        guard next != list else { return }
        list = next
        scheduleSave()
    }

    private func scheduleSave() {
        dirty = true
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: debounce, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard dirty else { return }
        do {
            try file.save(list)
            dirty = false
            warning = nil
            stamp = file.modificationDate()
        } catch {
            warning = TodoStore.unsavedWarning
            NSLog("Ready Room: couldn't save %@: %@", file.url.path, error.localizedDescription)
        }
    }

    /// Picks up hand edits to tasks.json. Called on the panel's 15-second tick.
    func reloadIfChanged() {
        let now = file.modificationDate()
        guard now != stamp else { return }
        absorb(file.load(), merge: true)
        stamp = file.modificationDate()
    }

    private func absorb(_ load: TodoLoad, merge: Bool) {
        switch load {
        case .ok(let disk):
            list = merge ? list.merged(disk: disk, keeping: editing) : disk
        case .missing:
            list = merge ? list.merged(disk: TodoList(), keeping: editing) : TodoList()
        case .corrupt:
            // On launch there's nothing to keep. Later, keep what's on screen and write it back out.
            warning = TodoStore.unreadableWarning
            if merge && !list.items.isEmpty { scheduleSave() }
        }
    }
}
