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
        // TASKS opened: put the panel away; a turn in progress carries on.
        window.onDisplaced = { [weak comms] in comms?.hide() }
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
            window.close()
            return
        }
        shown = true
        relayout()
        window.open(focus: false)
    }

    /// Centered on the TALK button, kept on screen, joined to it by the connector.
    func relayout() {
        guard shown, let row = slot.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(row) }) ?? NSScreen.main else { return }
        let s = CGFloat(model.cfg.scale)
        let win = window.cover(from: row.maxX, on: screen)
        let size = CGSize(width: CommsMetrics.panelSize.width * s, height: CommsMetrics.panelSize.height * s)
        let rect = TodoGeometry.detailRect(anchorY: row.midY, x: win.minX + FlyoutWindow.connector * s, size: size, bounds: win)
        state.scale = s
        state.anchorY = win.maxY - row.midY
        state.panelRect = CGRect(x: rect.minX - win.minX, y: win.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}
