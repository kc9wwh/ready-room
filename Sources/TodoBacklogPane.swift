import SwiftUI

/// Every task: open or done, sortable, with a pin toggle that picks the panel's five.
struct TodoBacklogPane: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var state: TodoFlyoutState

    private static let sortLabels: [TodoSort: String] = [.priority: "PRIORITY", .due: "DUE", .created: "CREATED", .title: "TITLE"]

    var body: some View {
        let t = model.theme
        let list = store.list
        let items = list.sorted(by: state.sort, ascending: state.ascending, done: state.showDone)
        TodoPanelFrame(theme: t, cfg: model.cfg, title: "BACKLOG",
                       footer: "\(list.items.count) TASKS · \(list.openCount) OPEN", close: { state.close() }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    TodoPill(theme: t, label: "OPEN \(list.openCount)", on: !state.showDone) { state.showDone = false }
                    TodoPill(theme: t, label: "DONE \(list.items.count - list.openCount)", on: state.showDone) { state.showDone = true }
                    Spacer()
                    Text("PINNED \(list.pinnedCount)/\(TodoLimits.maxPinned)").font(lfont(13)).tracking(0.8)
                        .foregroundColor(list.canPin ? t("dim") : t("warn"))
                }
                HStack(spacing: 4) {
                    todoLabel("SORT", t).frame(width: 34, alignment: .leading)
                    ForEach(TodoSort.allCases, id: \.self) { s in
                        let active = state.sort == s
                        TodoPill(theme: t, label: (Self.sortLabels[s] ?? "") + (active ? (state.ascending ? " ▲" : " ▼") : ""),
                                 hex: t.hexValue("pillNext"), on: active) {
                            if active { state.ascending.toggle() } else { state.sort = s; state.ascending = s == .due || s == .title }
                        }
                    }
                }
                Rectangle().fill(t("lineDim")).frame(height: 2)
                if items.isEmpty {
                    Text(state.showDone ? "NOTHING COMPLETED YET" : "NO OPEN TASKS · ＋ TO ADD ONE")
                        .font(lfont(14)).tracking(1).foregroundColor(t("dim"))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(items) { row($0, list: list, t: t) }
                    }
                }
            }
        }
    }

    private func row(_ item: TodoItem, list: TodoList, t: Theme) -> some View {
        let selected = state.target == .backlogDetail(item.id)
        return HStack(spacing: 6) {
            if !item.done {
                let canToggle = item.pinned || list.canPin
                Button { store.apply { $0.pinning(item.id, !item.pinned) } } label: {
                    Image(systemName: item.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(item.pinned ? t("accent") : t("dim"))
                        .frame(width: 22, height: 20)
                        .background(Color.black.opacity(0.02))
                        .contentShape(Rectangle())
                        .opacity(canToggle ? 1 : 0.35)
                }
                .buttonStyle(PressDim())
                .disabled(!canToggle)
                .help(item.pinned ? "Take off the panel" : canToggle ? "Show on the panel" : "The panel already has 5")
            }
            Button { state.open(selected ? .backlog : .backlogDetail(item.id)) } label: {
                HStack(spacing: 6) {
                    Text(item.priority.letter)
                        .font(lfont(12, 600))
                        .frame(width: 22, height: 18)
                        .surface(t, priorityHex(item.priority, t), RoundedRectangle(cornerRadius: 9))
                    Text(item.title.uppercased())
                        .font(lfont(15)).strikethrough(item.done)
                        .foregroundColor(selected ? t("accent") : item.done ? t("dim") : t("text"))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let (text, color) = dueText(item, now: model.now, t: t), !item.done {
                        Text(text).font(lfont(12)).foregroundColor(color).fixedSize()
                    }
                }
                .frame(maxHeight: .infinity)
                .background(Color.black.opacity(0.02))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
        }
        .frame(height: TodoBacklogMetrics.rowHeight)
        .background(alignment: .leading) {
            if selected { RoundedRectangle(cornerRadius: 4).fill(t("lineDim").opacity(0.6)) }
        }
        .background(GeometryReader { g in
            Color.clear.preference(key: TodoCascadeAnchor.self,
                                   value: selected ? g.frame(in: .named(TodoFlyoutRoot.space)).midY : nil)
        })
    }
}
