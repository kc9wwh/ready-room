import CoreGraphics
import Foundation

// The backlog's and the task detail's rules that need no SwiftUI: which rows show, the bar texts, the sort
// buttons and the panel's height. tests/TodoFlyoutLogicTests.swift covers them.

/// The backlog's [ALL][OPEN][DONE] group.
enum TodoBacklogFilter: CaseIterable {
    case all, open, done
}

/// The rows a backlog filter shows: open tasks, then done ones under a "DONE · n" rule.
struct TodoBacklogRows: Equatable {
    let open: [TodoItem]
    let done: [TodoItem]

    /// The rule only separates the two kinds, so it shows when both are listed.
    var showsDoneRule: Bool { !open.isEmpty && !done.isEmpty }
    var isEmpty: Bool { open.isEmpty && done.isEmpty }
    var count: Int { open.count + done.count }
}

extension TodoList {
    var doneCount: Int { items.count - openCount }

    func backlog(_ filter: TodoBacklogFilter, sort: TodoSort, ascending: Bool) -> TodoBacklogRows {
        let open = filter == .done ? [] : sorted(by: sort, ascending: ascending, done: false)
        let done = filter == .open ? [] : sorted(by: sort, ascending: ascending, done: true)
        return TodoBacklogRows(open: open, done: done)
    }
}

/// What a click on a sort button does.
enum TodoBacklogSort {
    /// The same column flips its direction; another one starts in its natural order (due and title
    /// ascending, priority and created descending).
    static func select(_ sort: TodoSort, current: TodoSort, ascending: Bool) -> (TodoSort, Bool) {
        sort == current ? (sort, !ascending) : (sort, sort == .due || sort == .title)
    }
}

/// The words on the backlog's and the detail's bars and buttons.
enum TodoFlyoutText {
    static let sortNames: [TodoSort: String] = [.priority: "PRIORITY", .due: "DUE", .created: "CREATED", .title: "TITLE"]

    /// The bottom bar: "9 TASKS · 7 OPEN".
    static func backlogFooter(_ list: TodoList) -> String {
        let n = list.items.count
        return "\(n) \(n == 1 ? "TASK" : "TASKS") · \(list.openCount) OPEN"
    }

    /// The top bar's code: "04-0007" for seven open tasks.
    static func backlogCode(_ list: TodoList) -> String { String(format: "04-%04d", list.openCount) }

    /// [ALL 9][OPEN 7][DONE 2], in `TodoBacklogFilter.allCases` order.
    static func filterLabels(_ list: TodoList) -> [String] {
        ["ALL \(list.items.count)", "OPEN \(list.openCount)", "DONE \(list.doneCount)"]
    }

    static func pinned(_ list: TodoList) -> String { "PINNED \(list.pinnedCount)/\(TodoLimits.maxPinned)" }
    static func pinnedFull(_ list: TodoList) -> Bool { !list.canPin }

    /// The lit sort button carries its direction: "PRIORITY ▾", "DUE ▴".
    static func sortLabel(_ sort: TodoSort, current: TodoSort, ascending: Bool) -> String {
        let name = sortNames[sort] ?? ""
        return sort == current ? name + (ascending ? " ▴" : " ▾") : name
    }

    /// "TODAY" in warn, an overdue date in pillNow, any other date in labelHi. Done tasks stay quiet.
    static func due(_ item: TodoItem, now: Date, calendar: Calendar = .current) -> (text: String, role: String)? {
        guard let due = item.due else { return nil }
        let date = "\(MON[due.month - 1]) \(due.day)"
        if item.done { return (date, "labelHi") }
        switch item.dueStatus(now: now, calendar: calendar) {
        case .today: return ("TODAY", "warn")
        case .overdue: return (date, "pillNow")
        case .future, .none: return (date, "labelHi")
        }
    }

    static func detailTitle(_ item: TodoItem, isNew: Bool) -> String { isNew ? "NEW TASK" : "TASK \(item.code)" }

    /// The detail's bottom bar: "LOGGED DEC 1 · PINNED".
    static func detailFooter(_ item: TodoItem, isNew: Bool, calendar: Calendar = .current) -> String {
        let pin = item.pinned ? "PINNED" : "UNPINNED"
        guard !isNew else { return "AWAITING TITLE · \(pin)" }
        let c = calendar.dateComponents([.month, .day], from: item.created)
        return "LOGGED \(MON[(c.month ?? 1) - 1]) \(c.day ?? 1) · \(pin)"
    }
}

/// The backlog panel's measurements, unscaled.
enum TodoBacklogLayout {
    static let width: CGFloat = 420
    static let rowHeight: CGFloat = 32
    /// The "DONE · n" rule between open and done rows, with its top margin.
    static let doneRuleHeight: CGFloat = 30
    static let minRows = 4
    /// Longer lists scroll.
    static let maxRows = 14
    /// Top bar, the filter and sort rows, and the rule, down to the first task row.
    static let topChrome: CGFloat = 118
    /// Under the last row: padding and the bottom bar.
    static let bottomChrome: CGFloat = 42
    /// The rail panel the bridge from the column lands on, in the bottom elbow's color.
    static let taskPanel: CGFloat = 50
    /// Rows stop this far short of the content's right edge; the selected row's connector starts there.
    static let rowTrailing: CGFloat = 12
    /// How far that connector reaches back inside the backlog from its edge: the row's right edge plus 4.
    static var connectorOverlap: CGFloat { 8 + rowTrailing - 4 }
    /// LIST's share of what the elbows and TASK leave; SORT takes the rest.
    static let listShare: CGFloat = 0.56

    static func height(rows: Int, doneRule: Bool) -> CGFloat {
        let shown = min(maxRows, max(minRows, rows))
        return topChrome + CGFloat(shown) * rowHeight + (doneRule ? doneRuleHeight : 0) + bottomChrome
    }

    static func height(_ rows: TodoBacklogRows) -> CGFloat { height(rows: rows.count, doneRule: rows.showsDoneRule) }

    static var minHeight: CGFloat { height(rows: minRows, doneRule: false) }

    /// The rail between the two elbows: LIST (merging into the top elbow), SORT, then TASK (merging
    /// into the bottom elbow).
    static let railSlots = [TodoRailSlot(weight: listShare), TodoRailSlot(weight: 1 - listShare),
                            TodoRailSlot(fixed: taskPanel)]
}

/// How tall one rail panel is: a fixed height, or a share of what the fixed ones leave.
struct TodoRailSlot: Equatable {
    var fixed: CGFloat? = nil
    var weight: CGFloat = 1
}

/// A flyout rail's panels between its two elbows, 5 apart. The first merges into the top elbow and the
/// last into the bottom one, so the elbows' height is taken off first.
enum TodoRailStack {
    static func heights(total: CGFloat, slots: [TodoRailSlot]) -> [CGFloat] {
        guard !slots.isEmpty else { return [] }
        let gaps = CGFloat(slots.count - 1) * LCARSSpec.panelGap
        let fixed = slots.compactMap(\.fixed).reduce(0, +)
        let free = max(0, total - 2 * LCARSElbow.height - gaps - fixed)
        let weights = slots.filter { $0.fixed == nil }.map(\.weight).reduce(0, +)
        return slots.map { slot in
            slot.fixed ?? (weights > 0 ? (free * slot.weight / weights).rounded() : 0)
        }
    }
}
