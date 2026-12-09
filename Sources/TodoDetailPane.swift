import SwiftUI

/// A task's detail, or a new task: title, priority, due date, notes, and pin / done / delete. The frame is
/// accent all round, its rail one "01 EDIT" panel.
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
            let accent = t.hexValue("accent")
            let title = TodoFlyoutText.detailTitle(editor.draft, isNew: editor.isNew)
            let footer = TodoFlyoutText.detailFooter(editor.draft, isNew: editor.isNew)
            TodoPanelFrame(theme: t, cfg: model.cfg, title: title, footer: footer,
                           back: showBack ? { state.open(.backlog) } : nil, arm: arm,
                           contentShown: state.phase == .open, railOverride: accent,
                           railPanels: [TodoRailPanel(code: "01", label: "EDIT", hex: accent)],
                           close: { cascade ? state.open(.backlog) : state.close() }) {
                // A fresh view per editor, so text fields never carry one task's text into another.
                TodoDetailFields(theme: t, editor: editor, state: state, now: model.now)
                    .id(ObjectIdentifier(editor))
            }
        }
    }
}

struct TodoDetailFields: View {
    let theme: Theme
    @ObservedObject var editor: TodoEditor
    @ObservedObject var state: TodoFlyoutState
    let now: Date

    private static let priorityLabels: [TodoPriority: String] = [.none: "NONE", .low: "LOW", .medium: "MED", .high: "HIGH"]
    private static let labelWidth: CGFloat = 64

    var body: some View {
        let t = theme
        let d = editor.draft
        VStack(alignment: .leading, spacing: 8) {
            LField(theme: t, label: "TITLE",
                   text: Binding(get: { editor.draft.title }, set: { v in editor.update { $0.title = v } }),
                   focused: state.focusedField == "title",
                   onFocus: { state.focusedField = $0 ? "title" : nil }, height: 26)
                .foregroundColor(t("accent"))
                .frame(height: 26)
            priorityRow(d, t)
            dueRow(d, t)
            dateRow(d, t).padding(.bottom, 2)
            LField(theme: t, label: "NOTES",
                   text: Binding(get: { editor.draft.notes }, set: { v in editor.update { $0.notes = v } }),
                   multiline: true, focused: state.focusedField == "notes",
                   onFocus: { state.focusedField = $0 ? "notes" : nil }, height: 26)
                .frame(maxHeight: .infinity)
            actions(d, t).padding(.top, 2)
        }
    }

    private func priorityRow(_ d: TodoItem, _ t: Theme) -> some View {
        HStack(spacing: 0) {
            todoLabel("PRIORITY", t).frame(width: Self.labelWidth, alignment: .leading)
            LGroup(theme: t, items: TodoPriority.allCases.map { p in
                LGroupItem(Self.priorityLabels[p] ?? "", role: priorityRole(p), width: 56) {
                    editor.update { $0.priority = p }
                }
            }, selected: TodoPriority.allCases.firstIndex(of: d.priority), height: 22)
        }
    }

    /// TODAY lit in warn, TMRW and +1 WK in accent, then CLEAR, which is never lit.
    private func dueRow(_ d: TodoItem, _ t: Theme) -> some View {
        let today = DayDate(now)
        return HStack(spacing: 0) {
            todoLabel("DUE", t).frame(width: Self.labelWidth, alignment: .leading)
            LGroup(theme: t, items: [
                LGroupItem("TODAY", role: "warn", width: 56) { editor.update { $0.due = today } },
                LGroupItem("TMRW", width: 56) { editor.update { $0.due = today.adding(days: 1) } },
                LGroupItem("+1 WK", width: 56) { editor.update { $0.due = today.adding(days: 7) } },
                LGroupItem("CLEAR", enabled: d.due != nil, width: 56) { editor.update { $0.due = nil } },
            ], selected: quickIndex(d.due, today: today), height: 22)
        }
    }

    /// The date as MM · DD · YYYY readouts, with how it reads today ("TODAY", "DEC 5").
    private func dateRow(_ d: TodoItem, _ t: Theme) -> some View {
        HStack(spacing: 0) {
            todoLabel("DATE", t).frame(width: Self.labelWidth, alignment: .leading)
            LDateSegments(theme: t, date: Binding(get: { editor.draft.due?.date() },
                                                 set: { v in editor.update { $0.due = v.map { DayDate($0) } } }),
                          height: 24)
            if let due = TodoFlyoutText.due(d, now: now) {
                Text(due.text).font(lfont(12)).tracking(0.8).foregroundColor(t(due.role)).padding(.leading, 12)
            }
        }
    }

    /// [UNPIN][DONE] on the left, [DELETE] on the right; DELETE turns to CONFIRM for 3 seconds.
    private func actions(_ d: TodoItem, _ t: Theme) -> some View {
        HStack(spacing: 4) {
            LPill(theme: t, label: d.pinned ? "UNPIN" : (editor.canPin ? "PIN" : "PINNED 5/5"),
                  lit: d.pinned, height: 26, enabled: !d.done && editor.canPin) { editor.togglePin() }
            LPill(theme: t, label: d.done ? "REOPEN" : "DONE", role: "pillNext", height: 26, enabled: !editor.isNew) {
                editor.toggleDone()
            }
            Spacer()
            LPill(theme: t, label: editor.deleteArmed ? "CONFIRM" : "DELETE", role: editor.deleteArmed ? "pillNow" : "alert",
                  height: 26, enabled: !editor.isNew) {
                if editor.delete() { state.back() }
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
