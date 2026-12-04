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

/// How far the open/close animation has got: the connector bar extends first, then the panel grows.
enum TodoFlyoutPhase: Int { case closed, bar, open }

/// Shared by the TASKS rows, the menu bar and the flyout: which mode is open, and how the flyout is laid out.
@MainActor
final class TodoFlyoutState: ObservableObject {
    @Published var target: TodoFlyoutTarget?
    /// What's drawn: the target while open, and the last one while it animates closed.
    @Published var drawn: TodoFlyoutTarget?
    @Published var phase = TodoFlyoutPhase.closed
    /// Edits the task in the detail panel (nil for the backlog alone).
    @Published var editor: TodoEditor?
    /// Whether the flyout has keyboard focus (and so floats above other windows).
    @Published var focused = false

    // Layout, in the flyout window's own coordinates (top-left origin), already scaled.
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    /// Middle of the selected backlog row, flyout coordinates; set by the backlog view.
    @Published var cascadeY: CGFloat?

    // Backlog view settings, kept while the app runs.
    @Published var sort = TodoSort.priority
    @Published var ascending = false
    @Published var showDone = false

    /// The same target again closes the flyout; another one switches to it.
    func toggle(_ t: TodoFlyoutTarget) { target = target == t ? nil : t }
    func open(_ t: TodoFlyoutTarget) { target = t }
    func close() { target = nil }

    /// Esc: from a backlog task back to the backlog, otherwise closed.
    func back() {
        if case .backlogDetail = target { target = .backlog } else { target = nil }
    }
}

/// A borderless panel that can take keyboard focus and closes on Esc.
final class TodoFlyoutPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor
final class TodoFlyoutWindow: NSObject, NSWindowDelegate {
    /// Gap between the column and the flyout's panel, bridged by the connector bar (unscaled points).
    static let connector: CGFloat = 26
    static let barDuration = 0.12
    static let growDuration = 0.3

    private let model: Model
    private let state: TodoFlyoutState
    private let rows: TodoRowsWindow
    private let panel: TodoFlyoutPanel
    private var watches: [AnyCancellable] = []
    private var shown: TodoFlyoutTarget?
    private var closing: DispatchWorkItem?

    init(model: Model, state: TodoFlyoutState, rows: TodoRowsWindow) {
        self.model = model
        self.state = state
        self.rows = rows
        panel = TodoFlyoutPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                                styleMask: [.borderless], backing: .buffered, defer: true)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = desktopOverlayLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.delegate = self
        panel.onCancel = { [weak state] in state?.back() }
        panel.contentView = FirstClickHostingView(rootView: TodoFlyoutRoot(model: model, store: model.todos, state: state))

        // @Published fires before the value is stored: use the value handed over.
        watches.append(state.$target.removeDuplicates().sink { [weak self] t in
            DispatchQueue.main.async { self?.show(t) }
        })
        watches.append(model.todos.$list.sink { [weak self] list in
            DispatchQueue.main.async { self?.listChanged(list) }
        })
        watches.append(state.$showDone.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.relayout() }
        })
        rows.onMove = { [weak self] in self?.relayout() }
        // Float only while Ready Room is really the active app and the flyout has focus. macOS can refuse
        // activation, and then the flyout must stay on the desktop rather than float without the keyboard.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateLevel() }
            }
        }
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
        store.editing = target.taskID
        prepareEditor(for: target)
        state.drawn = target
        closing?.cancel()
        closing = nil
        let wasOpen = shown != nil
        shown = target
        relayout()
        if !wasOpen {
            state.phase = .closed
            panel.orderFrontRegardless()
            NSApp.activate()
            panel.makeKey()
            withAnimation(.easeOut(duration: Self.barDuration)) { state.phase = .bar }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration) { [weak self] in
                guard let self, self.shown != nil else { return }
                withAnimation(.easeOut(duration: Self.growDuration)) { self.state.phase = .open }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.growDuration) { [weak self] in self?.focusTitleIfNew() }
            }
        } else {
            if !panel.isKeyWindow {
                NSApp.activate()
                panel.makeKey()
            }
            focusTitleIfNew()
        }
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
        withAnimation(.easeIn(duration: 0.22)) { state.phase = .bar }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(.easeIn(duration: Self.barDuration)) { self.state.phase = .closed }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.barDuration) { [weak self] in
                guard let self, self.shown == nil else { return }
                self.panel.orderOut(nil)
                self.state.drawn = nil
                self.state.editor = nil
            }
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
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
    /// The panel is placed by the target's anchor row or the TASKS header.
    func relayout() {
        guard let target = shown, let rowsFrame = rows.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(rowsFrame) }) ?? NSScreen.main else { return }
        let s = CGFloat(model.cfg.scale)
        let vis = screen.visibleFrame
        let win = CGRect(x: rowsFrame.maxX, y: vis.minY, width: max(0, vis.maxX - rowsFrame.maxX), height: vis.height)
        panel.setFrame(win, display: true)
        let x = win.minX + Self.connector * s
        let bounds = CGRect(x: win.minX, y: win.minY, width: win.width, height: win.height)

        let anchor: CGFloat
        let rect: CGRect
        switch target {
        case .detail(let id):
            let index = model.todos.list.panel.firstIndex { $0.id == id }
            // A task that left the panel (unpinned, done) keeps the row it was opened from.
            anchor = index.flatMap { rows.rowCenterY($0) } ?? screenY(state.anchorY, win)
            rect = TodoGeometry.detailRect(anchorY: anchor, x: x, size: scaled(TodoGeometry.detailSize, s), bounds: bounds)
        case .new:
            anchor = rows.headerCenterY ?? rowsFrame.maxY
            rect = TodoGeometry.detailRect(anchorY: anchor, x: x, size: scaled(TodoGeometry.detailSize, s), bounds: bounds)
        case .backlog, .backlogDetail:
            anchor = rows.headerCenterY ?? rowsFrame.maxY
            let headerBottom = rows.headerBottomY ?? rowsFrame.maxY
            // Up to the top of the column, never above it.
            let top = min(vis.maxY, (rows.host?.frame.maxY ?? vis.maxY))
            let column = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: max(0, top - bounds.minY))
            let size = CGSize(width: TodoGeometry.backlogWidth * s, height: backlogHeight() * s)
            rect = TodoGeometry.backlogRect(headerBottomY: headerBottom - 6 * s, x: x, size: size, bounds: column)
        }
        state.scale = s
        state.anchorY = win.maxY - anchor
        state.panelRect = CGRect(x: rect.minX - win.minX, y: win.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Room for the backlog's rows, unscaled: header, controls, rows, padding.
    private func backlogHeight() -> CGFloat {
        let list = model.todos.list
        let count = state.showDone ? list.items.count - list.openCount : list.openCount
        return max(240, 20 + 66 + CGFloat(max(count, 1)) * TodoBacklogMetrics.rowHeight + 24)
    }

    private func screenY(_ viewY: CGFloat, _ win: CGRect) -> CGFloat { win.maxY - viewY }
    private func scaled(_ size: CGSize, _ s: CGFloat) -> CGSize { CGSize(width: size.width * s, height: size.height * s) }

    // MARK: Float while focused

    func windowDidBecomeKey(_ notification: Notification) { updateLevel() }

    func windowDidResignKey(_ notification: Notification) {
        updateLevel()
        model.todos.flush()
    }

    /// In front while it has the keyboard; otherwise back onto the desktop, still open, until clicked again.
    private func updateLevel() {
        let focused = NSApp.isActive && panel.isKeyWindow
        panel.level = focused ? .floating : desktopOverlayLevel
        state.focused = focused
    }
}

enum TodoBacklogMetrics {
    static let rowHeight: CGFloat = 26
}
