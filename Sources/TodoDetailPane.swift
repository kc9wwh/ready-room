import SwiftUI

/// A task's detail, or a new task: title, priority, due date, notes, and pin / done / delete.
struct TodoDetailPane: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var state: TodoFlyoutState
    /// Opened from the backlog: closing goes back to it.
    let cascade: Bool
    /// Shown in the backlog's place (no room beside it), so it needs a way back.
    var showBack = false
    var arm: TodoArm? = nil

    var body: some View {
        let t = model.theme
        if let editor = state.editor {
            let logged = editor.draft.created
            TodoPanelFrame(theme: t, cfg: model.cfg, title: editor.isNew ? "NEW TASK" : "TASK \(editor.draft.code)",
                           footer: editor.isNew ? "AWAITING TITLE" : "LOGGED \(MON[(parts(logged).month ?? 1) - 1]) \(parts(logged).day ?? 1)",
                           back: showBack ? { state.open(.backlog) } : nil, arm: arm,
                           contentShown: state.phase == .open,
                           close: { cascade ? state.open(.backlog) : state.close() }) {
                // A fresh view per editor, so text fields never carry one task's text into another.
                TodoDetailFields(theme: t, editor: editor, state: state)
                    .id(ObjectIdentifier(editor))
            }
        }
    }
}

struct TodoDetailFields: View {
    let theme: Theme
    @ObservedObject var editor: TodoEditor
    @ObservedObject var state: TodoFlyoutState

    private static let priorityLabels: [TodoPriority: String] = [.none: "NONE", .low: "LOW", .medium: "MED", .high: "HIGH"]

    var body: some View {
        let t = theme
        let d = editor.draft
        let today = DayDate(Date())
        VStack(alignment: .leading, spacing: 7) {
            LField(theme: t, label: "TITLE",
                   text: Binding(get: { editor.draft.title }, set: { v in editor.update { $0.title = v } }),
                   focused: state.focusedField == "title",
                   onFocus: { state.focusedField = $0 ? "title" : nil })

            HStack(spacing: 4) {
                todoLabel("PRIORITY", t).frame(width: 58, alignment: .leading)
                LGroup(theme: t, items: TodoPriority.allCases.map { p in
                    LGroupItem(Self.priorityLabels[p] ?? "", role: priorityRole(p)) {
                        editor.update { $0.priority = p }
                    }
                }, selected: TodoPriority.allCases.firstIndex(of: d.priority))
            }

            HStack(spacing: 4) {
                todoLabel("DUE", t).frame(width: 58, alignment: .leading)
                LGroup(theme: t, items: [
                    LGroupItem("TODAY") { editor.update { $0.due = today } },
                    LGroupItem("TMRW") { editor.update { $0.due = today.adding(days: 1) } },
                    LGroupItem("+1 WK") { editor.update { $0.due = today.adding(days: 7) } },
                ], selected: quickIndex(d.due, today: today))
                LPill(theme: t, label: "CLEAR", lit: false, enabled: d.due != nil) { editor.update { $0.due = nil } }
            }
            HStack(spacing: 6) {
                Color.clear.frame(width: 58, height: 1)
                LDateSegments(theme: t, date: Binding(get: { editor.draft.due?.date() },
                                                     set: { v in editor.update { $0.due = v.map { DayDate($0) } } }))
                if let (text, color) = dueText(d, now: Date(), t: t) {
                    Text(text).font(lfont(13, 600)).foregroundColor(color)
                }
            }

            LField(theme: t, label: "NOTES",
                   text: Binding(get: { editor.draft.notes }, set: { v in editor.update { $0.notes = v } }),
                   multiline: true, focused: state.focusedField == "notes",
                   onFocus: { state.focusedField = $0 ? "notes" : nil })
                .frame(maxHeight: .infinity)

            HStack(spacing: 4) {
                LPill(theme: t, label: d.pinned ? "UNPIN" : (editor.canPin ? "PIN" : "PINNED 5/5"),
                      lit: d.pinned, enabled: !d.done && editor.canPin) { editor.togglePin() }
                LPill(theme: t, label: d.done ? "REOPEN" : "DONE", role: "pillNext", enabled: !editor.isNew) {
                    editor.toggleDone()
                }
                Spacer()
                LPill(theme: t, label: editor.deleteArmed ? "CONFIRM" : "DELETE", role: "alert",
                      lit: editor.deleteArmed, enabled: !editor.isNew) {
                    if editor.delete() { state.back() }
                }
            }
        }
    }

    /// Which of TODAY, TMRW or +1 WK the due date is, if any.
    private func quickIndex(_ due: DayDate?, today: DayDate) -> Int? {
        guard let due else { return nil }
        if due == today { return 0 }
        if due == today.adding(days: 1) { return 1 }
        if due == today.adding(days: 7) { return 2 }
        return nil
    }
}
