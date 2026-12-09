import SwiftUI

/// Every task: open or done, sortable, with a pin light that picks the panel's five. The rail reads LIST,
/// SORT and TASK, where the bridge from the column lands.
struct TodoBacklogPane: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var state: TodoFlyoutState
    var arm: TodoArm? = nil

    var body: some View {
        let t = model.theme
        let list = store.list
        let rows = list.backlog(state.filter, sort: state.sort, ascending: state.ascending)
        let slots = TodoBacklogLayout.railSlots
        TodoPanelFrame(theme: t, cfg: model.cfg, title: "BACKLOG", footer: TodoFlyoutText.backlogFooter(list), arm: arm,
                       contentShown: state.phase == .open,
                       titleSegments: [LBarSegment("BACKLOG", role: "railCore"),
                                       LBarSegment(TodoFlyoutText.backlogCode(list), role: "railAgenda", width: 72)],
                       footerSegments: [LBarSegment(TodoFlyoutText.backlogFooter(list), role: "pillNow"),
                                        LBarSegment("", role: "railAgenda", width: 72)],
                       railPanels: [TodoRailPanel(code: "07", label: "LIST", hex: t.hexValue("railCore"), slot: slots[0]),
                                    TodoRailPanel(code: "11", label: "SORT", hex: t.hexValue("cap"), slot: slots[1]),
                                    TodoRailPanel(label: "TASK", hex: t.hexValue("pillNow"), slot: slots[2])],
                       armHex: t.hexValue("pillNow"),
                       close: { state.close() }) {
            VStack(alignment: .leading, spacing: 0) {
                filterRow(list, t)
                sortRow(t).padding(.top, 10)
                LRule(theme: t).padding(.top, 12)
                if rows.isEmpty {
                    Text(state.filter == .done ? "NOTHING COMPLETED YET" : "NO OPEN TASKS · ＋ TO ADD ONE")
                        .font(lfont(14)).tracking(1).foregroundColor(t("labelHi"))
                        .padding(.top, 12)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(rows.open) { row($0, list: list, t: t) }
                        if rows.showsDoneRule { doneRule(rows.done.count, t) }
                        ForEach(rows.done) { row($0, list: list, t: t) }
                    }
                    .padding(.trailing, TodoBacklogLayout.rowTrailing)
                }
                .padding(.top, 8)
            }
        }
    }

    /// [ALL n][OPEN n][DONE n], and how many of the panel's five are taken.
    private func filterRow(_ list: TodoList, _ t: Theme) -> some View {
        let labels = TodoFlyoutText.filterLabels(list)
        let filters = TodoBacklogFilter.allCases
        return HStack(spacing: 4) {
            LGroup(theme: t, items: filters.enumerated().map { i, f in
                LGroupItem(labels[i], width: 62) { state.filter = f }
            }, selected: filters.firstIndex(of: state.filter), height: 24, unlitRole: "railAgenda")
            Spacer(minLength: 8)
            Text(TodoFlyoutText.pinned(list)).font(lfont(13)).tracking(0.8)
                .foregroundColor(t(TodoFlyoutText.pinnedFull(list) ? "warn" : "labelHi"))
        }
        .frame(height: 24)
    }

    /// SORT, then a button per column; the lit one shows its direction.
    private func sortRow(_ t: Theme) -> some View {
        let sorts = TodoSort.allCases
        return HStack(spacing: 4) {
            todoLabel("SORT", t).frame(width: 36, alignment: .leading)
            LGroup(theme: t, items: sorts.map { s in
                LGroupItem(TodoFlyoutText.sortLabel(s, current: state.sort, ascending: state.ascending), role: "pillNext") {
                    (state.sort, state.ascending) = TodoBacklogSort.select(s, current: state.sort, ascending: state.ascending)
                }
            }, selected: sorts.firstIndex(of: state.sort), height: 24, unlitRole: "railAgenda")
        }
        .frame(height: 24)
    }

    /// "DONE · n" and a thin bar, between the open rows and the done ones.
    private func doneRule(_ count: Int, _ t: Theme) -> some View {
        HStack(spacing: 10) {
            todoLabel("DONE · \(count)", t)
            Capsule(style: .continuous).fill(t("pillAllDay")).frame(height: 4)
        }
        .frame(height: 24)
        .padding(.top, TodoBacklogLayout.doneRuleHeight - 24)
    }

    private func row(_ item: TodoItem, list: TodoList, t: Theme) -> some View {
        let selected = state.target == .backlogDetail(item.id)
        return HStack(spacing: 9) {
            pinLight(item, list: list, t: t)
            Button { state.open(selected ? .backlog : .backlogDetail(item.id)) } label: {
                HStack(spacing: 9) {
                    LPill(theme: t, label: item.priority.letter, role: item.done ? "pillAllDay" : priorityRole(item.priority),
                          height: 20, width: 34)
                    Text(item.title.uppercased())
                        .font(lfont(15)).strikethrough(item.done)
                        .foregroundColor(t(selected ? "accent" : item.done ? "labelHi" : "text"))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let due = TodoFlyoutText.due(item, now: model.now) {
                        Text(due.text).font(lfont(12)).foregroundColor(t(due.role)).fixedSize()
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
        }
        .frame(height: TodoBacklogLayout.rowHeight)
        .background(GeometryReader { g in
            Color.clear.preference(key: TodoCascadeAnchor.self,
                                   value: selected ? g.frame(in: .named(TodoFlyoutRoot.space)).midY : nil)
        })
    }

    /// Lit when the task is on the panel. Done tasks show a dark light that does nothing.
    @ViewBuilder
    private func pinLight(_ item: TodoItem, list: TodoList, t: Theme) -> some View {
        let light = LIndicator(theme: t, lit: item.pinned && !item.done, size: 10, style: .solid)
        if item.done {
            light.frame(width: 10, height: 20)
        } else {
            let canToggle = item.pinned || list.canPin
            Button { store.apply { $0.pinning(item.id, !item.pinned) } } label: {
                light
                    .frame(width: 10, height: 20)
                    .contentShape(Rectangle().inset(by: -6))
                    .opacity(canToggle ? 1 : 0.35)
            }
            .buttonStyle(PressDim())
            .disabled(!canToggle)
            .help(item.pinned ? "Take off the panel" : canToggle ? "Show on the panel" : "The panel already has 5")
        }
    }
}
