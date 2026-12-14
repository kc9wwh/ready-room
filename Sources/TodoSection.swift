import AppKit
import Combine
import SwiftUI

// The TASKS section. Like the audio buttons, the panel only leaves a gap of the right size; the rows are
// drawn in a small click-taking window of their own laid exactly over it, so the rest of the panel stays
// click-through.

enum TodoMetrics {
    static let headerHeight: CGFloat = 24
    static let gap: CGFloat = 4
    static let rowHeight: CGFloat = 25
    static let rows = TodoLimits.maxPinned
    static var height: CGFloat { headerHeight + gap + rowHeight * CGFloat(rows) }
    /// Transparent room around the rows (not on the right, where the flyout joins) so their shadows
    /// aren't cut at the window's edge.
    static let shadowRoom: CGFloat = 8

    /// Distance from the slot's top to the middle of row `index`, unscaled.
    static func rowCenter(_ index: Int) -> CGFloat { headerHeight + gap + rowHeight * (CGFloat(index) + 0.5) }
}

/// Reports where the TASKS section left room for its rows.
struct TodoSlotFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = nextValue() ?? value }
}

/// The empty, correctly sized gap in the panel, plus the store's warning if it has one.
struct TodoSlot: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: TodoMetrics.height)
                .background(GeometryReader { g in
                    Color.clear.preference(key: TodoSlotFrame.self, value: g.frame(in: .named(RootView.space)))
                })
            if let warning = model.todos.warning {
                Text(warning).font(lfont(12)).tracking(0.8).foregroundColor(model.theme("warn"))
            }
        }
    }
}

/// Theme role for a priority's pill.
func priorityRole(_ p: TodoPriority) -> String {
    switch p {
    case .high: return "alert"
    case .medium: return "warn"
    case .low: return "info"
    case .none: return "pill"
    }
}

/// Theme role for a priority's pill, as its color.
func priorityHex(_ p: TodoPriority, _ t: Theme) -> String { t.hexValue(priorityRole(p)) }

/// "TODAY", or a short date colored by how close it is.
func dueText(_ item: TodoItem, now: Date, t: Theme) -> (String, Color)? {
    guard let due = item.due else { return nil }
    switch item.dueStatus(now: now) {
    case .today: return ("TODAY", t("warn"))
    case .overdue: return ("\(MON[due.month - 1]) \(due.day)", t("alert"))
    default: return ("\(MON[due.month - 1]) \(due.day)", t("dim"))
    }
}

/// The header buttons and the five pinned rows.
struct TodoRows: View {
    @ObservedObject var model: Model
    @ObservedObject var store: TodoStore
    @ObservedObject var flyout: TodoFlyoutState

    var body: some View {
        let t = model.theme
        let panel = store.list.panel
        PopoutObserver(popouts: model.popouts) {
            let flashing = model.popouts.isFlashing(.todo)
            let stub = model.popouts.connector(for: .todo) == .stubAndCap
            VStack(alignment: .leading, spacing: 0) {
                header(t, flashing: flashing, stub: stub)
                Color.clear.frame(height: TodoMetrics.gap)
                ForEach(0..<TodoMetrics.rows, id: \.self) { i in
                    if i < panel.count { row(panel[i], t, flashing: flashing, stub: stub) } else { emptyRow(t) }
                }
            }
            .modifier(Halo())
            // The connector bar sits outside the text shadow, so it's shaded exactly like the flyout's half.
            .background(alignment: .topLeading) { headerBar(t, stub: stub) }
            // One faint fill behind everything, outside the text shadow, so clicks land.
            .background(clickCatcher)
        }
    }

    /// Where the connector bar leaves the header: from inside the + pill for a new task, from inside
    /// BACKLOG for the backlog. The pills sit on top of it, so it reads as coming out of the button.
    private var headerBarStart: CGFloat? {
        switch flyout.drawn {
        case .new?: return 20
        case .backlog?, .backlogDetail?: return ColumnChrome.bridgeStart(plusWidth: Self.headerPlusWidth, gap: 4)
        default: return nil
        }
    }

    private static let headerPlusWidth: CGFloat = 30

    private var headerBarOut: Bool { headerBarStart != nil && flyout.phase != .closed }

    private func headerBar(_ t: Theme, stub: Bool) -> some View {
        GeometryReader { g in
            let start = headerBarStart ?? 0
            if headerBarOut {
                if stub {
                    LSegmentShape(first: false, last: true, radius: FlyoutWindow.barHeight / 2)
                        .fill(t("pillNow"))
                        .frame(width: 14, height: FlyoutWindow.barHeight)
                        .modifier(Raised())
                        .offset(x: max(0, g.size.width - 14),
                                y: (TodoMetrics.headerHeight - FlyoutWindow.barHeight) / 2)
                } else {
                    Rectangle().fill(t("pillNow"))
                        .frame(width: max(0, g.size.width - start + 4), height: FlyoutWindow.barHeight)
                        .modifier(Raised())
                        .offset(x: start, y: (TodoMetrics.headerHeight - FlyoutWindow.barHeight) / 2)
                }
            }
        }
    }

    private func header(_ t: Theme, flashing: Bool, stub: Bool) -> some View {
        let barOut = headerBarOut
        let backlogOpen = flyout.target == .backlog || { if case .backlogDetail = flyout.target { return true }; return false }()
        let newFlash = flashing && flyout.lastRequested == .new
        let backlogFlash = flashing && (flyout.lastRequested == .backlog || {
            if case .backlogDetail? = flyout.lastRequested { return true }; return false
        }())
        return HStack(spacing: 4) {
            LGroup(theme: t, items: [
                LGroupItem("+", role: newFlash ? "alert" : "pillNext", alwaysLit: true, width: Self.headerPlusWidth,
                           font: .system(size: 16, weight: .heavy)) { flyout.toggle(.new) },
                LGroupItem("BACKLOG \(store.list.openCount)", role: backlogFlash ? "alert" : "pillNow") { flyout.toggle(.backlog) },
            ], selected: (backlogOpen || backlogFlash) ? 1 : nil, height: 20, unlitRole: "pill")
            .help(backlogOpen ? "Every task" : "New task or every task")
            Spacer(minLength: 4)
            Text("PINNED \(store.list.pinnedCount)/\(TodoLimits.maxPinned)").font(lfont(12)).tracking(0.8).foregroundColor(t("dim"))
                .opacity(barOut && !stub ? 0 : 1)
        }
        .frame(height: TodoMetrics.headerHeight)
    }

    private func row(_ item: TodoItem, _ t: Theme, flashing: Bool, stub: Bool) -> some View {
        let selected = flyout.target == .detail(item.id)
        let rowFlash = flashing && flyout.lastRequested == .detail(item.id)
        let showStub = selected && stub && flyout.phase != .closed
        return HStack(spacing: 8) {
            Button { complete(item) } label: {
                LPill(theme: t, label: item.priority.letter,
                      role: rowFlash ? "alert" : priorityRole(item.priority), height: 20, width: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
            .help("Mark done")
            Button { flyout.toggle(.detail(item.id)) } label: {
                HStack(spacing: 8) {
                    Text(item.title.uppercased())
                        .font(lfont(15))
                        .foregroundColor(rowFlash ? t("alert") : selected ? t("accent") : t("text"))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let (text, color) = dueText(item, now: model.now, t: t) {
                        Text(text).font(lfont(12)).foregroundColor(rowFlash ? t("alert") : color).fixedSize()
                    }
                    if showStub {
                        LSegmentShape(first: false, last: true, radius: FlyoutWindow.barHeight / 2)
                            .fill(Color(hex: priorityHex(item.priority, t)))
                            .frame(width: 14, height: FlyoutWindow.barHeight)
                    }
                }
                .padding(.horizontal, rowFlash ? 4 : 0)
                .background {
                    if rowFlash { RoundedRectangle(cornerRadius: 4).fill(t("alert").opacity(0.22)) }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
        }
        .frame(height: TodoMetrics.rowHeight)
    }

    /// An open slot: a dim pill and a dot. Clicking it starts a new task.
    private func emptyRow(_ t: Theme) -> some View {
        Button { flyout.open(.new) } label: {
            HStack(spacing: 8) {
                LPill(theme: t, label: "", role: "pillAllDay", lit: false, height: 20, width: 34)
                Text("·").font(lfont(15)).foregroundColor(t("dim"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: TodoMetrics.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help("New task")
    }

    private func complete(_ item: TodoItem) {
        store.apply { $0.completing(item.id, now: Date()) }
    }
}

/// The rows at the panel's `layout.scale`, sized to the slot.
struct ScaledTodoRows: View {
    @ObservedObject var model: Model
    let flyout: TodoFlyoutState

    var body: some View {
        let s = CGFloat(model.cfg.scale)
        let w = model.todoSlotFrame?.width ?? 0
        let pad = TodoMetrics.shadowRoom
        TodoRows(model: model, store: model.todos, flyout: flyout)
            .frame(width: w, height: TodoMetrics.height)
            .padding(.leading, pad).padding(.vertical, pad)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: (w + pad) * s, height: (TodoMetrics.height + pad * 2) * s, alignment: .topLeading)
    }
}

/// A borderless panel just above the desktop icons: clickable, but below every normal window.
@MainActor
func makeDesktopOverlayPanel<Content: View>(size: CGSize, content: Content) -> NSPanel {
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.hidesOnDeactivate = false
    p.becomesKeyOnlyIfNeeded = true
    p.isReleasedWhenClosed = false
    // Above the desktop icons, or Finder's desktop would take the clicks; still below every normal window.
    p.level = desktopOverlayLevel
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    p.contentView = FirstClickHostingView(rootView: content)
    return p
}

let desktopOverlayLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

/// Keeps the rows' window over the gap in the panel, and tells the flyout where each row is on screen.
@MainActor
final class TodoRowsWindow {
    private let model: Model
    private let panel: NSPanel
    private var watch: AnyCancellable?
    weak var host: NSWindow?
    /// Called after the rows move, so the flyout can follow.
    var onMove: (() -> Void)?

    init(model: Model, flyout: TodoFlyoutState) {
        self.model = model
        panel = makeDesktopOverlayPanel(size: CGSize(width: 300, height: TodoMetrics.height),
                                        content: ScaledTodoRows(model: model, flyout: flyout))
        // @Published fires before the value is stored, so use the value handed over, on the next turn.
        watch = model.$todoSlotFrame.removeDuplicates().sink { [weak self] frame in
            DispatchQueue.main.async { self?.place(frame) }
        }
    }

    func place() { place(model.todoSlotFrame) }

    private func place(_ slot: CGRect?) {
        guard let host, let slot, model.showTasks else {
            panel.orderOut(nil)
            onMove?()
            return
        }
        let s = CGFloat(model.cfg.scale)
        let h = host.frame
        let pad = TodoMetrics.shadowRoom * s
        // Panel coordinates run top-down; screen coordinates run bottom-up.
        panel.setFrame(NSRect(x: h.minX + slot.minX * s - pad, y: h.maxY - (slot.minY + TodoMetrics.height) * s - pad,
                              width: slot.width * s + pad, height: TodoMetrics.height * s + pad * 2), display: true)
        panel.orderFrontRegardless()
        onMove?()
    }

    /// The rows on screen (the window less its shadow room), or nil while TASKS is hidden.
    var frame: CGRect? {
        guard panel.isVisible else { return nil }
        let pad = TodoMetrics.shadowRoom * CGFloat(model.cfg.scale)
        let f = panel.frame
        return CGRect(x: f.minX + pad, y: f.minY + pad, width: f.width - pad, height: f.height - pad * 2)
    }

    /// Screen y of the middle of panel row `index`.
    func rowCenterY(_ index: Int) -> CGFloat? {
        guard let f = frame else { return nil }
        return f.maxY - TodoMetrics.rowCenter(index) * CGFloat(model.cfg.scale)
    }

    /// Screen y of the bottom of the header (where the backlog sits).
    var headerBottomY: CGFloat? {
        guard let f = frame else { return nil }
        return f.maxY - TodoMetrics.headerHeight * CGFloat(model.cfg.scale)
    }

    /// Screen y of the middle of the header.
    var headerCenterY: CGFloat? {
        guard let f = frame else { return nil }
        return f.maxY - TodoMetrics.headerHeight / 2 * CGFloat(model.cfg.scale)
    }
}
