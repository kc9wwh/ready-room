import CoreGraphics
import Foundation

let todoFlyoutLogicTests: [(String, () throws -> Void)] = [
    ("testBacklogFilterSplitsOpenAndDone", testBacklogFilterSplitsOpenAndDone),
    ("testBacklogFilterCounts", testBacklogFilterCounts),
    ("testBacklogBarTexts", testBacklogBarTexts),
    ("testBacklogPinnedReadout", testBacklogPinnedReadout),
    ("testBacklogSortSelection", testBacklogSortSelection),
    ("testBacklogSortLabels", testBacklogSortLabels),
    ("testBacklogDueRoles", testBacklogDueRoles),
    ("testDetailBarTexts", testDetailBarTexts),
    ("testBacklogHeightFollowsRows", testBacklogHeightFollowsRows),
    ("testBacklogRailKeepsTaskPanelUnderTheBridge", testBacklogRailKeepsTaskPanelUnderTheBridge),
    ("testRailStackShapes", testRailStackShapes),
    ("testFlyoutPanelSizes", testFlyoutPanelSizes),
]

func testFlyoutPanelSizes() {
    // The R2 backlog and task detail: 420 wide, and 374 × 400.
    check(TodoGeometry.backlogWidth == 420, "backlog width \(TodoGeometry.backlogWidth)")
    check(TodoGeometry.detailSize == CGSize(width: 374, height: 400), "detail size \(TodoGeometry.detailSize)")
    // The connector to the detail starts 4 past the row's right edge, inside the backlog.
    check(TodoBacklogLayout.connectorOverlap == 16, "connector overlap \(TodoBacklogLayout.connectorOverlap)")
}

/// Nine tasks, seven open, two done; five pinned.
private func demoBacklog() -> TodoList {
    TodoList(items: [
        item(1, "Send Acme renewal proposal", priority: .high, due: "2026-12-04", pinned: true),
        item(2, "Finalize Q1 roadmap", priority: .high, due: "2026-12-05", pinned: true),
        item(3, "Review platform RFC", priority: .medium, due: "2026-12-08", pinned: true),
        item(4, "Book flights for offsite", priority: .low, due: "2026-12-03", pinned: true),
        item(5, "Renew passport", pinned: true),
        item(6, "Draft Globex cutover plan", priority: .medium, due: "2026-12-11"),
        item(7, "Update Stark fleet labels", priority: .low, due: "2026-12-14"),
        item(8, "File umbrella bug report", priority: .high, done: true),
        item(9, "Prep Initech QBR", priority: .medium, done: true),
    ])
}

func testBacklogFilterSplitsOpenAndDone() {
    let list = demoBacklog()
    let all = list.backlog(.all, sort: .priority, ascending: false)
    check(ids(all.open) == [1, 2, 3, 6, 4, 7, 5], "ALL open rows: \(ids(all.open))")
    check(ids(all.done) == [8, 9], "ALL done rows: \(ids(all.done))")
    check(all.showsDoneRule, "ALL hides the DONE rule")

    let open = list.backlog(.open, sort: .priority, ascending: false)
    check(ids(open.open) == ids(all.open) && open.done.isEmpty && !open.showsDoneRule, "OPEN: \(open)")

    let done = list.backlog(.done, sort: .priority, ascending: false)
    check(done.open.isEmpty && ids(done.done) == [8, 9] && !done.showsDoneRule, "DONE: \(done)")

    let none = TodoList(items: [item(1, "one")]).backlog(.all, sort: .priority, ascending: false)
    check(!none.showsDoneRule, "DONE rule with nothing done")
    check(TodoList().backlog(.all, sort: .priority, ascending: false).isEmpty, "empty list has rows")
}

func testBacklogFilterCounts() {
    let list = demoBacklog()
    check(list.doneCount == 2, "done count \(list.doneCount)")
    check(TodoFlyoutText.filterLabels(list) == ["ALL 9", "OPEN 7", "DONE 2"], "\(TodoFlyoutText.filterLabels(list))")
    check(TodoBacklogFilter.allCases == [.all, .open, .done], "filter order")
}

func testBacklogBarTexts() {
    let list = demoBacklog()
    check(TodoFlyoutText.backlogFooter(list) == "9 TASKS · 7 OPEN", TodoFlyoutText.backlogFooter(list))
    check(TodoFlyoutText.backlogCode(list) == "04-0007", TodoFlyoutText.backlogCode(list))
    check(TodoFlyoutText.backlogFooter(TodoList()) == "0 TASKS · 0 OPEN", "empty footer")
    let one = TodoList(items: [item(1, "one")])
    check(TodoFlyoutText.backlogFooter(one) == "1 TASK · 1 OPEN", TodoFlyoutText.backlogFooter(one))
}

func testBacklogPinnedReadout() {
    let full = demoBacklog()
    check(TodoFlyoutText.pinned(full) == "PINNED 5/5" && TodoFlyoutText.pinnedFull(full), "full panel")
    let some = TodoList(items: [item(1, "one", pinned: true), item(2, "two")])
    check(TodoFlyoutText.pinned(some) == "PINNED 1/5" && !TodoFlyoutText.pinnedFull(some), "one pinned")
}

func testBacklogSortSelection() {
    // Another column starts in its natural direction: due and title ascending, the rest descending.
    check(TodoBacklogSort.select(.due, current: .priority, ascending: false) == (.due, true), "due not ascending")
    check(TodoBacklogSort.select(.title, current: .priority, ascending: false) == (.title, true), "title not ascending")
    check(TodoBacklogSort.select(.created, current: .due, ascending: true) == (.created, false), "created not descending")
    // The same column again flips its direction.
    check(TodoBacklogSort.select(.priority, current: .priority, ascending: false) == (.priority, true), "no flip")
    check(TodoBacklogSort.select(.due, current: .due, ascending: true) == (.due, false), "no flip back")
}

func testBacklogSortLabels() {
    check(TodoFlyoutText.sortLabel(.priority, current: .priority, ascending: false) == "PRIORITY ▾", "descending arrow")
    check(TodoFlyoutText.sortLabel(.due, current: .due, ascending: true) == "DUE ▴", "ascending arrow")
    check(TodoFlyoutText.sortLabel(.created, current: .priority, ascending: false) == "CREATED", "arrow on an idle column")
    check(TodoFlyoutText.sortLabel(.title, current: .priority, ascending: true) == "TITLE", "arrow on an idle column")
}

func testBacklogDueRoles() {
    let now = at(2026, 12, 4)
    let today = TodoFlyoutText.due(item(1, "a", due: "2026-12-04"), now: now, calendar: chicago)
    check(today?.text == "TODAY" && today?.role == "warn", "today: \(String(describing: today))")
    let late = TodoFlyoutText.due(item(2, "b", due: "2026-12-03"), now: now, calendar: chicago)
    check(late?.text == "DEC 3" && late?.role == "pillNow", "overdue: \(String(describing: late))")
    let later = TodoFlyoutText.due(item(3, "c", due: "2026-12-05"), now: now, calendar: chicago)
    check(later?.text == "DEC 5" && later?.role == "labelHi", "future: \(String(describing: later))")
    check(TodoFlyoutText.due(item(4, "d"), now: now, calendar: chicago) == nil, "no due date has a label")
    // Done rows show their date quietly, however late.
    let done = TodoFlyoutText.due(item(5, "e", due: "2026-12-01", done: true), now: now, calendar: chicago)
    check(done?.text == "DEC 1" && done?.role == "labelHi", "done: \(String(describing: done))")
}

func testDetailBarTexts() {
    let pinned = item(1, "Send Acme renewal proposal", pinned: true, created: at(2026, 12, 1, 9))
    check(TodoFlyoutText.detailFooter(pinned, isNew: false, calendar: chicago) == "LOGGED DEC 1 · PINNED",
          TodoFlyoutText.detailFooter(pinned, isNew: false, calendar: chicago))
    let loose = item(2, "Renew passport", created: at(2026, 11, 28, 9))
    check(TodoFlyoutText.detailFooter(loose, isNew: false, calendar: chicago) == "LOGGED NOV 28 · UNPINNED",
          TodoFlyoutText.detailFooter(loose, isNew: false, calendar: chicago))
    let fresh = item(3, "", pinned: true)
    check(TodoFlyoutText.detailFooter(fresh, isNew: true, calendar: chicago) == "AWAITING TITLE · PINNED",
          TodoFlyoutText.detailFooter(fresh, isNew: true, calendar: chicago))
    check(TodoFlyoutText.detailTitle(pinned, isNew: false) == "TASK \(pinned.code)", "detail title")
    check(TodoFlyoutText.detailTitle(fresh, isNew: true) == "NEW TASK", "new title")
}

func testBacklogHeightFollowsRows() {
    let list = demoBacklog()
    let all = list.backlog(.all, sort: .priority, ascending: false)
    let open = list.backlog(.open, sort: .priority, ascending: false)
    let h9 = TodoBacklogLayout.height(all)
    let h7 = TodoBacklogLayout.height(open)
    check(h9 - h7 == 2 * TodoBacklogLayout.rowHeight + TodoBacklogLayout.doneRuleHeight, "rows don't drive height: \(h9) \(h7)")
    // Never shorter than the rail needs, never taller than the visible rows.
    let empty = TodoBacklogLayout.height(TodoList().backlog(.all, sort: .priority, ascending: false))
    check(empty >= TodoBacklogLayout.minHeight, "too short: \(empty)")
    let many = TodoList(items: (1...60).map { item($0, "t\($0)") }).backlog(.all, sort: .priority, ascending: false)
    check(TodoBacklogLayout.height(many) == TodoBacklogLayout.height(rows: TodoBacklogLayout.maxRows, doneRule: false),
          "too tall: \(TodoBacklogLayout.height(many))")
    check(TodoBacklogLayout.rowHeight == 32, "rows are 32 tall")
}

func testBacklogRailKeepsTaskPanelUnderTheBridge() {
    // LIST and SORT share what the elbows and the TASK panel leave, 5 apart.
    for h: CGFloat in [300, 520, 800] {
        let rail = TodoRailStack.heights(total: h, slots: TodoBacklogLayout.railSlots)
        let elbows = 2 * LCARSElbow.height
        let used = rail.reduce(0, +) + 2 * LCARSSpec.panelGap
        check(rail.count == 3 && abs(used - (h - elbows)) < 0.5, "rail panels don't fill \(h): \(rail)")
        check(rail[0] >= rail[1] && rail[1] > 0, "LIST/SORT at \(h): \(rail)")
        check(rail[2] == TodoBacklogLayout.taskPanel, "TASK panel at \(h): \(rail)")
    }
}

func testRailStackShapes() {
    // One panel takes the whole rail between the elbows.
    check(TodoRailStack.heights(total: 400, slots: [TodoRailSlot()]) == [400 - 2 * LCARSElbow.height], "one panel")
    // Too short: flexible panels shrink to nothing, fixed ones keep their height.
    let tight = TodoRailStack.heights(total: 150, slots: [TodoRailSlot(), TodoRailSlot(fixed: 50)])
    check(tight == [0, 50], "tight rail: \(tight)")
    // Equal weights split evenly.
    let even = TodoRailStack.heights(total: 2 * LCARSElbow.height + 205, slots: [TodoRailSlot(), TodoRailSlot()])
    check(even == [100, 100], "even split: \(even)")
    check(TodoRailStack.heights(total: 400, slots: []).isEmpty, "no panels")
}
