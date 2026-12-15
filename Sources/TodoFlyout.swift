import AppKit
import Combine
import SwiftUI

// The task flyout: one borderless window to the right of the column that shows a task's detail, a new
// task, or the backlog, and grows out of whichever row or button opened it. Everything outside the drawn
// panels is fully transparent, so clicks there fall through to the desktop.

/// What the task flyout is showing.
enum TodoFlyoutTarget: Equatable {
    case detail(UUID)
    case new
    case backlog
    case backlogDetail(UUID)

    var taskID: UUID? {
        switch self {
        case .detail(let id), .backlogDetail(let id): return id
        case .new, .backlog: return nil
        }
    }

    var isBacklog: Bool {
        switch self {
        case .backlog, .backlogDetail: return true
        case .detail, .new: return false
        }
    }
}

/// Shared by the TASKS rows, the menu bar and the flyout: which mode is open, and how the flyout is laid out.
@MainActor
final class TodoFlyoutState: ObservableObject, FlyoutAnimating {
    @Published var target: TodoFlyoutTarget?
    /// What's drawn: the target while open, and the last one while it animates closed.
    @Published var drawn: TodoFlyoutTarget?
    @Published var phase = FlyoutPhase.closed
    /// Edits the task in the detail panel (nil for the backlog alone).
    @Published var editor: TodoEditor?
    /// Whether the flyout has keyboard focus (and so floats above other windows).
    @Published var focused = false
    /// Which field in the detail panel has focus, for its accent underline.
    @Published var focusedField: String?

    // Layout, in the flyout window's own coordinates (top-left origin), already scaled.
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    @Published var connector: PopoutConnector = .full(length: LCARSSpec.bridgeGap)
    /// Last trigger clicked (`.new`, `.backlog`, `.detail(id)`), so overflow flash highlights it.
    @Published var lastRequested: TodoFlyoutTarget? = nil
    /// Middle of the selected backlog row, flyout coordinates; set by the backlog view.
    @Published var cascadeY: CGFloat?

    // Backlog view settings, kept while the app runs.
    @Published var sort = TodoSort.priority
    @Published var ascending = false
    @Published var filter = TodoBacklogFilter.all

    /// The same target again closes the flyout; another one switches to it.
    func toggle(_ t: TodoFlyoutTarget) {
        lastRequested = t
        target = target == t ? nil : t
    }
    func open(_ t: TodoFlyoutTarget) {
        lastRequested = t
        target = t
    }
    func close() { target = nil }

    /// Esc: from a backlog task back to the backlog, otherwise closed.
    func back() {
        if case .backlogDetail = target { target = .backlog } else { target = nil }
    }
}

/// The TASKS flyout: which panel shows for which target, and where it goes. The window, its levels and
/// the open and close animation are the shared `FlyoutWindow`.
@MainActor
final class TodoFlyoutWindow {
    private let model: Model
    private let state: TodoFlyoutState
    private let rows: TodoRowsWindow
    private let window: FlyoutWindow
    private var panel: FlyoutPanel { window.panel }
    private var watches: [AnyCancellable] = []
    private var shown: TodoFlyoutTarget?

    init(model: Model, state: TodoFlyoutState, rows: TodoRowsWindow) {
        self.model = model
        self.state = state
        self.rows = rows
        window = FlyoutWindow(state: state, content: TodoFlyoutRoot(model: model, store: model.todos, state: state),
                              glass: TodoFlyoutRoot(model: model, store: model.todos, state: state, layer: .underlay))
        window.onCancel = { [weak state] in state?.back() }
        window.onResignKey = { [weak model] in model?.todos.flush() }

        // @Published fires before the value is stored: use the value handed over.
        watches.append(state.$target.removeDuplicates().sink { [weak self] t in
            DispatchQueue.main.async { self?.show(t) }
        })
        watches.append(model.todos.$list.sink { [weak self] list in
            DispatchQueue.main.async { self?.listChanged(list) }
        })
        watches.append(state.$filter.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.relayout() }
        })
        rows.onMove = { [weak self] in self?.relayout() }
    }

    // MARK: Opening and closing

    private func show(_ target: TodoFlyoutTarget?) {
        let store = model.todos
        guard let target, model.showTasks, rows.frame != nil else {
            store.editing = nil
            store.flush()
            collapse()
            return
        }
        let previous = shown
        shown = target
        guard registerAndPlace(for: target) else {
            shown = previous
            if previous == nil {
                store.editing = nil
                state.editor = nil
                state.target = nil
            } else {
                state.target = previous
            }
            return
        }
        store.editing = target.taskID
        prepareEditor(for: target)
        state.drawn = target
        window.open(focus: true) { [weak self] in self?.focusTitleIfNew() }
    }

    /// One editor per task; switching to another task (or to a new one) starts a fresh one.
    private func prepareEditor(for target: TodoFlyoutTarget) {
        let store = model.todos
        switch target {
        case .new:
            if state.editor?.isNew != true || shown != .new { replaceEditor(TodoEditor(store: store, item: nil)) }
        case .detail(let id), .backlogDetail(let id):
            if state.editor?.draft.id != id, let item = store.list.item(id) { replaceEditor(TodoEditor(store: store, item: item)) }
        case .backlog:
            state.editor = nil
        }
    }

    /// A focused text field can keep showing the old task's text after its binding changes, and the next
    /// keystroke would write that into the new task. End editing first.
    private func replaceEditor(_ editor: TodoEditor) {
        panel.makeFirstResponder(nil)
        state.editor = editor
    }

    /// A new task starts with the cursor in its title. SwiftUI focus state is a macro CI rejects, so use AppKit.
    private func focusTitleIfNew() {
        guard shown == .new, let root = panel.contentView, let field = firstTextField(in: root) else { return }
        panel.makeFirstResponder(field)
    }

    private func firstTextField(in view: NSView) -> NSTextField? {
        if let f = view as? NSTextField, f.isEditable { return f }
        for sub in view.subviews { if let f = firstTextField(in: sub) { return f } }
        return nil
    }

    /// Shrinks the panel, retracts the bar, then takes the window away.
    private func collapse() {
        guard shown != nil else { return }
        shown = nil
        model.popouts.close(.todo)
        window.close { [weak self] in
            self?.state.drawn = nil
            self?.state.editor = nil
        }
    }

    /// A task that vanished (deleted here or in the file) closes its detail. Otherwise follow the list:
    /// a new priority moves the task's row, and the backlog's height follows its count.
    private func listChanged(_ list: TodoList) {
        if let id = state.target?.taskID, list.item(id) == nil {
            state.back()
            return
        }
        relayout()
    }

    // MARK: Layout

    /// Window: from the column's right edge to the screen's edge, top to bottom of the usable screen.
    /// The panel is placed inside the coordinator's assigned slot and anchored to the row or header.
    func relayout() {
        guard let target = shown else { return }
        _ = registerAndPlace(for: target)
    }

    private func registerAndPlace(for target: TodoFlyoutTarget) -> Bool {
        guard let rowsFrame = rows.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(rowsFrame) }) ?? NSScreen.main else { return false }
        let s = CGFloat(model.cfg.scale)
        let hostFrame = rows.host?.frame ?? rowsFrame
        if model.popouts.strip.width <= 0 {
            model.popouts.updateStrip(leftColumn: hostFrame, rightComms: model.popouts.rightCommsFrame,
                                      visible: screen.visibleFrame, scale: s)
        }
        let anchor: CGFloat
        let pref: CGSize
        let minSize: CGSize
        let align: PopoutAnchorAlign
        switch target {
        case .detail(let id):
            let index = model.todos.list.panel.firstIndex { $0.id == id }
            if let center = index.flatMap({ rows.rowCenterY($0) }) {
                anchor = center
            } else {
                let winTop = screen.visibleFrame.maxY
                anchor = state.anchorY > 0 ? winTop - state.anchorY : rowsFrame.midY
            }
            pref = scaled(TodoGeometry.detailSize, s)
            minSize = CGSize(width: 300 * s, height: 240 * s)
            align = .center
        case .new:
            anchor = rows.headerCenterY ?? rowsFrame.maxY
            pref = scaled(TodoGeometry.detailSize, s)
            minSize = CGSize(width: 300 * s, height: 240 * s)
            align = .center
        case .backlog:
            anchor = rows.headerCenterY ?? rowsFrame.maxY
            pref = CGSize(width: TodoGeometry.backlogWidth * s, height: backlogHeight() * s)
            minSize = CGSize(width: 340 * s, height: 260 * s)
            align = .fromBottom(18 * s)
        case .backlogDetail:
            anchor = rows.headerCenterY ?? rowsFrame.maxY
            let fullW = TodoGeometry.backlogWidth + FlyoutWindow.connector + TodoGeometry.detailSize.width
            let fullH = max(backlogHeight(), TodoGeometry.detailSize.height)
            pref = CGSize(width: fullW * s, height: fullH * s)
            minSize = CGSize(width: 340 * s, height: 260 * s)
            align = .fromBottom(18 * s)
        }
        let assigned = model.popouts.openOrUpdate(PopoutCoordinator.Entry(
            id: .todo, side: .left, anchorY: anchor,
            preferredSize: pref, minSize: minSize, anchorAlign: align,
            applySlot: { [weak self] slot in self?.applySlot(slot) }
        ))
        return assigned != nil
    }

    private func applySlot(_ slot: PopoutSlot) {
        guard let rowsFrame = rows.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(rowsFrame) }) ?? NSScreen.main else { return }
        let s = CGFloat(model.cfg.scale)
        let win = window.cover(from: rowsFrame.maxX, on: screen)
        state.scale = s
        state.connector = slot.connector
        state.anchorY = win.maxY - slot.connectorY
        state.panelRect = CGRect(x: slot.rect.minX - win.minX,
                                 y: win.maxY - slot.rect.maxY,
                                 width: slot.rect.width,
                                 height: slot.rect.height)
    }

    /// Tall enough for the rows the filter shows, up to `TodoBacklogLayout.maxRows`, unscaled. Clamped to
    /// the column's height by the caller; longer lists scroll.
    private func backlogHeight() -> CGFloat {
        TodoBacklogLayout.height(model.todos.list.backlog(state.filter, sort: state.sort, ascending: state.ascending))
    }

    private func scaled(_ size: CGSize, _ s: CGFloat) -> CGSize { CGSize(width: size.width * s, height: size.height * s) }
}
