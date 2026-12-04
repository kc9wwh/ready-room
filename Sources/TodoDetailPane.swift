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
        VStack(alignment: .leading, spacing: 7) {
            TextField("TITLE", text: Binding(get: { editor.draft.title }, set: { v in editor.update { $0.title = v } }))
                .textFieldStyle(.plain)
                .font(lfont(18))
                .foregroundColor(t("accent"))
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) { Rectangle().fill(t("lineDim")).frame(height: 2) }

            HStack(spacing: 4) {
                todoLabel("PRIORITY", t).frame(width: 58, alignment: .leading)
                ForEach(TodoPriority.allCases, id: \.self) { p in
                    TodoPill(theme: t, label: Self.priorityLabels[p] ?? "", hex: priorityHex(p, t), on: d.priority == p) {
                        editor.update { $0.priority = p }
                    }
                }
            }

            HStack(spacing: 4) {
                todoLabel("DUE", t).frame(width: 58, alignment: .leading)
                let today = DayDate(Date())
                TodoPill(theme: t, label: "TODAY", on: d.due == today) { editor.update { $0.due = today } }
                TodoPill(theme: t, label: "TMRW", on: d.due == today.adding(days: 1)) { editor.update { $0.due = today.adding(days: 1) } }
                TodoPill(theme: t, label: "+1 WK", on: d.due == today.adding(days: 7)) { editor.update { $0.due = today.adding(days: 7) } }
                TodoPill(theme: t, label: "CLEAR", enabled: d.due != nil) { editor.update { $0.due = nil } }
            }
            HStack(spacing: 6) {
                Color.clear.frame(width: 58, height: 1)
                DatePicker("", selection: Binding(get: { editor.draft.due?.date() ?? Date() },
                                                  set: { v in editor.update { $0.due = DayDate(v) } }),
                           displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .font(lfont(14))
                    .opacity(d.due == nil ? 0.5 : 1)
                if let (text, color) = dueText(d, now: Date(), t: t) {
                    Text(text).font(lfont(13, 600)).foregroundColor(color)
                }
            }

            todoLabel("NOTES", t)
            TextEditor(text: Binding(get: { editor.draft.notes }, set: { v in editor.update { $0.notes = v } }))
                .font(lfont(15))
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(t("lineDim").opacity(0.35)))
                .frame(maxHeight: .infinity)

            HStack(spacing: 4) {
                TodoPill(theme: t, label: d.pinned ? "UNPIN" : (editor.canPin ? "PIN" : "PINNED 5/5"),
                         on: d.pinned, enabled: !d.done && editor.canPin) { editor.togglePin() }
                TodoPill(theme: t, label: d.done ? "REOPEN" : "DONE", hex: t.hexValue("pillNext"), on: true,
                         enabled: !editor.isNew) { editor.toggleDone() }
                Spacer()
                TodoPill(theme: t, label: editor.deleteArmed ? "CONFIRM" : "DELETE", hex: t.hexValue("alert"),
                         on: editor.deleteArmed, enabled: !editor.isNew) {
                    if editor.delete() { state.back() }
                }
            }
        }
    }
}
