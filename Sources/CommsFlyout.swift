import AppKit
import Combine
import SwiftUI

// The COMMS flyout: the conversation and what she's doing, grown out of the TALK button. The window, its
// levels and the open and close animation are the shared `FlyoutWindow`. It never takes the keyboard when
// it opens, so talking to her doesn't pull focus from the app in front; a click on it does. It floats over
// that app while it's open anyway, except when pinned and idle.

@MainActor
final class CommsFlyoutState: ObservableObject, FlyoutAnimating {
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    // Layout, in the flyout window's own coordinates (top-left origin), already scaled.
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1
    @Published var connector: PopoutConnector = .full(length: LCARSSpec.bridgeGap)
}

@MainActor
final class CommsFlyoutWindow {
    private let model: Model
    private let comms: CommsModel
    private let state: CommsFlyoutState
    private let slot: CommsSlotWindow
    private let window: FlyoutWindow
    private var watch: AnyCancellable?
    private var floatWatch: AnyCancellable?
    /// Out on screen (or growing out). The controller reads it to know whether the strip's visualizer shows.
    private(set) var shown = false {
        didSet { if shown != oldValue { onShownChange?() } }
    }
    /// After `shown` changes. This window's own `isOpen` sink can land after the controller's, so the
    /// controller re-checks the visualizer driver here rather than reading `shown` too early.
    var onShownChange: (() -> Void)?

    /// The slot doesn't move this window itself: the controller owns `slot.onMove` and calls `relayout()`.
    init(model: Model, comms: CommsModel, state: CommsFlyoutState, slot: CommsSlotWindow, spectrum: SpectrumMonitor,
         viz: VizDriver) {
        self.model = model
        self.comms = comms
        self.state = state
        self.slot = slot
        window = FlyoutWindow(state: state,
                              content: CommsFlyoutRoot(model: model, comms: comms, state: state, spectrum: spectrum, viz: viz),
                              glass: CommsFlyoutRoot(model: model, comms: comms, state: state, spectrum: spectrum, viz: viz,
                                                     layer: .underlay))
        // Esc ends the turn, like the close cap.
        window.onCancel = { [weak comms] in comms?.close() }
        // @Published fires before the value is stored: use the value handed over.
        watch = comms.$isOpen.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.show(open) }
        }
        // In front of the app you're in while she's live, without taking its keyboard.
        floatWatch = Publishers.CombineLatest3(comms.$isOpen, comms.$state, comms.$pinned)
            .map { CommsModel.floatsAboveApps(isOpen: $0, state: $1, pinned: $2) }
            .removeDuplicates()
            .sink { [weak self] floats in
                DispatchQueue.main.async { self?.window.floatsUnfocused = floats }
            }
    }

    /// Runs the show rule again after a config change (the display mode, COMMS on or off). Call it outside an
    /// `isOpen` publish, where `comms.isOpen` already holds the current value.
    func sync() { show(comms.isOpen) }

    /// Out only in flyout mode; in panel mode the side panel follows `isOpen` instead.
    private func show(_ open: Bool) {
        guard open, model.showComms, comms.config.display == .flyout, slot.frame != nil else {
            guard shown else { return }
            shown = false
            model.popouts.close(.comms)
            window.close()
            return
        }
        shown = true
        guard registerAndPlace() else {
            shown = false
            comms.close()
            return
        }
        window.open(focus: false)
    }

    /// Centered on the TALK button, kept on screen, joined to it by the connector.
    func relayout() {
        guard shown else { return }
        _ = registerAndPlace()
    }

    private func registerAndPlace() -> Bool {
        guard let row = slot.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(row) }) ?? NSScreen.main else { return false }
        let s = CGFloat(model.cfg.scale)
        let hostFrame = slot.host?.frame ?? row
        if model.popouts.strip.width <= 0 {
            model.popouts.updateStrip(leftColumn: hostFrame, rightComms: model.popouts.rightCommsFrame,
                                      visible: screen.visibleFrame, scale: s)
        }
        let pref = CGSize(width: CommsMetrics.panelSize.width * s, height: CommsMetrics.panelSize.height * s)
        let minSize = CGSize(width: 300 * s, height: 220 * s)
        let assigned = model.popouts.openOrUpdate(PopoutCoordinator.Entry(
            id: .comms, side: .left, anchorY: row.midY,
            preferredSize: pref, minSize: minSize, anchorAlign: .center,
            applySlot: { [weak self] popoutSlot in self?.applySlot(popoutSlot) }
        ))
        return assigned != nil
    }

    private func applySlot(_ popoutSlot: PopoutSlot) {
        guard let row = slot.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(row) }) ?? NSScreen.main else { return }
        let s = CGFloat(model.cfg.scale)
        let win = window.cover(from: row.maxX, on: screen)
        state.scale = s
        state.connector = popoutSlot.connector
        state.anchorY = win.maxY - popoutSlot.connectorY
        state.panelRect = CGRect(x: popoutSlot.rect.minX - win.minX,
                                 y: win.maxY - popoutSlot.rect.maxY,
                                 width: popoutSlot.rect.width,
                                 height: popoutSlot.rect.height)
    }
}
