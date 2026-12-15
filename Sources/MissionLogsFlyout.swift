import AppKit
import Combine
import SwiftUI

// MISSION LOGS: a compact LCARS pop-out beside the COMMS side panel for browsing the away teams' past debriefs.
// The window, its levels and the open/close animation are the shared FlyoutWindow; it opens leftward from the
// panel with coverLeft, and the connector bar meets the panel's right edge.

/// Everything the log browser reads: the flyout's animation, the scan, the search and the selected debrief.
@MainActor
final class MissionLogsFlyoutState: ObservableObject, FlyoutAnimating {
    @Published var isOpen = false
    @Published var drawn = false
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    // Layout, in the flyout window's own coordinates (top-left origin), already scaled.
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    @Published var connector: PopoutConnector = .full(length: LCARSSpec.bridgeGap)

    @Published private(set) var logs: [MissionLog] = []
    @Published var query = ""
    /// The search field has the keyboard, for its accent underline.
    @Published var searching = false
    @Published var selectedID: String?
    /// A file handed in by a DRAFT link, selected once the flyout has reloaded.
    private var pendingPath: String?

    let root: String

    init(root: String) {
        self.root = root
    }

    var selected: MissionLog? { logs.first { $0.id == selectedID } }
    var filtered: [MissionLog] { MissionLog.filter(logs, query: query) }

    func toggle() { isOpen ? close() : open() }
    func open() { isOpen = true }
    func close() { isOpen = false }

    /// Opens on one markdown file, which the reader shows once the flyout has reloaded.
    func open(path: String) {
        pendingPath = path
        isOpen = true
    }

    /// Selects the file `open(path:)` handed in, reading it in when the scan doesn't have it.
    func selectPending() {
        guard let path = pendingPath else { return }
        pendingPath = nil
        logs = MissionLog.including(path: path, in: logs)
        guard logs.contains(where: { $0.id == path }) else { return }
        selectedID = path
    }

    /// Esc: from a debrief back to the list, then out.
    func back() {
        if selectedID != nil { selectedID = nil } else { close() }
    }

    func select(_ id: String) { selectedID = id }

    /// Reads the missions folder again, keeping a selected log if it's still there.
    func reload() {
        logs = MissionLogScanner.scan(root: root)
        if let id = selectedID, !logs.contains(where: { $0.id == id }) { selectedID = nil }
    }
}

@MainActor
final class MissionLogsFlyoutWindow {
    private let model: Model
    private let state: MissionLogsFlyoutState
    private let window: FlyoutWindow
    private var watch: AnyCancellable?
    private var watchSelection: AnyCancellable?
    private var shown = false
    private var commsPanel = CGRect.zero
    private var anchorY: CGFloat = 0
    private weak var screen: NSScreen?
    private var animateNextLayout = false

    init(model: Model, root: String) {
        self.model = model
        self.state = MissionLogsFlyoutState(root: root)
        self.window = FlyoutWindow(
            state: state,
            content: MissionLogsFlyoutRoot(model: model, state: state),
            glass: MissionLogsFlyoutRoot(model: model, state: state, layer: .underlay))
        window.onCancel = { [weak state] in state?.back() }
        watch = state.$isOpen.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.show(open) }
        }
        // The reader is larger than the list, so opening one grows the panel (and going back shrinks it).
        watchSelection = state.$selectedID.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.shown else { return }
                _ = self.registerAndPlace(animated: true)
            }
        }
    }

    var isOpen: Bool { state.isOpen }

    func toggle(commsPanel: CGRect, anchorY: CGFloat, on screen: NSScreen) {
        self.commsPanel = commsPanel
        self.anchorY = anchorY
        self.screen = screen
        state.toggle()
    }

    /// Opens on one file (a DRAFT link). Already open, the reader switches to it straight away.
    func open(path: String, commsPanel: CGRect, anchorY: CGFloat, on screen: NSScreen) {
        self.commsPanel = commsPanel
        self.anchorY = anchorY
        self.screen = screen
        let alreadyOpen = state.isOpen
        state.open(path: path)
        if alreadyOpen { state.selectPending() }
    }

    func close() { state.close() }

    func relayout(commsPanel: CGRect, anchorY: CGFloat, on screen: NSScreen) {
        self.commsPanel = commsPanel
        self.anchorY = anchorY
        self.screen = screen
        guard shown else { return }
        _ = registerAndPlace(animated: false)
    }

    private func show(_ open: Bool) {
        guard open else {
            guard shown else { return }
            shown = false
            model.popouts.close(.missionLogs)
            window.close { [weak self] in self?.state.drawn = false }
            return
        }
        guard self.screen != nil, commsPanel.width > 0 else { return }
        state.reload()
        state.selectPending()
        shown = true
        guard registerAndPlace(animated: false) else {
            shown = false
            state.isOpen = false
            return
        }
        state.drawn = true
        window.open(focus: true)
    }

    private func registerAndPlace(animated: Bool) -> Bool {
        guard shown, screen != nil else { return false }
        let s = CGFloat(model.cfg.scale)
        let reading = state.selectedID != nil
        let pref = reading
            ? CGSize(width: 860 * s, height: 900 * s)
            : CGSize(width: MissionLogsMetrics.listWidth * s, height: MissionLogsMetrics.listHeight * s)
        let minSize = CGSize(width: 340 * s, height: 260 * s)
        animateNextLayout = animated
        let assigned = model.popouts.openOrUpdate(PopoutCoordinator.Entry(
            id: .missionLogs, side: .right, anchorY: anchorY,
            preferredSize: pref, minSize: minSize, anchorAlign: .center,
            applySlot: { [weak self] slot in self?.applySlot(slot) }
        ))
        animateNextLayout = false
        return assigned != nil
    }

    private func applySlot(_ slot: PopoutSlot) {
        guard let screen else { return }
        let animated = animateNextLayout
        animateNextLayout = false
        let s = CGFloat(model.cfg.scale)
        let win = window.coverLeft(of: commsPanel, on: screen)
        let apply = {
            self.state.scale = s
            self.state.connector = slot.connector
            self.state.anchorY = win.maxY - slot.connectorY
            self.state.panelRect = CGRect(x: slot.rect.minX - win.minX,
                                          y: win.maxY - slot.rect.maxY,
                                          width: slot.rect.width,
                                          height: slot.rect.height)
        }
        if animated {
            withAnimation(.easeOut(duration: FlyoutWindow.growDuration)) { apply() }
        } else {
            apply()
        }
    }
}
