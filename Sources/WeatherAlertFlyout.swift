import AppKit
import Combine
import SwiftUI

// The weather bulletin flyout: grows out of the active ATMOS alert line using the shared FlyoutWindow +
// TodoPanelFrame pattern. Clicking outside settles it back onto the desktop without closing; CLOSE, Esc,
// clicking the alert line again, or opening another flyout closes it and stops audio immediately.

@MainActor
final class WeatherAlertFlyoutState: ObservableObject, FlyoutAnimating {
    @Published var isOpen = false
    @Published var drawn = false
    @Published var phase = FlyoutPhase.closed
    @Published var focused = false
    // Layout, in the flyout window's own coordinates (top-left origin), already scaled.
    @Published var anchorY: CGFloat = 0
    @Published var panelRect = CGRect.zero
    @Published var scale: CGFloat = 1

    @Published var selectedID: String?
    @Published var alerts: [WxAlert] = []
    @Published var expired = false

    var current: WxAlert? {
        if let selectedID, let hit = alerts.first(where: { $0.id == selectedID }) { return hit }
        return alerts.first
    }

    func toggle() { isOpen.toggle() }
    func open() { isOpen = true }
    func close() { isOpen = false }
    func select(_ id: String) { selectedID = id }
}

@MainActor
final class WeatherAlertFlyoutWindow {
    private let model: Model
    private let state: WeatherAlertFlyoutState
    private let audio: WeatherAudioPlayer
    private let slot: WeatherAlertSlotWindow
    private let window: FlyoutWindow
    private var openWatch: AnyCancellable?
    private var selectionWatch: AnyCancellable?
    private var alertsWatch: AnyCancellable?
    private var cfgWatch: AnyCancellable?
    private var shown = false
    private var lastConfigTone: Bool?
    weak var host: NSWindow?

    static let panelSize = CGSize(width: 416, height: 492)

    init(model: Model, state: WeatherAlertFlyoutState, audio: WeatherAudioPlayer, slot: WeatherAlertSlotWindow) {
        self.model = model
        self.state = state
        self.audio = audio
        self.slot = slot

        audio.toneEnabled = model.cfg.atmosAlertTone
        audio.voicePreference = model.cfg.atmosVoice
        lastConfigTone = model.cfg.atmosAlertTone

        window = FlyoutWindow(
            state: state,
            content: WeatherAlertFlyoutRoot(model: model, state: state, audio: audio),
            glass: WeatherAlertFlyoutRoot(model: model, state: state, audio: audio, layer: .underlay)
        )
        window.onCancel = { [weak state] in state?.close() }
        window.onDisplaced = { [weak state] in state?.close() }

        openWatch = state.$isOpen.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.show(open) }
        }
        selectionWatch = state.$selectedID.removeDuplicates().sink { [weak self] id in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.audio.state.isActive && self.audio.state.alertID != id {
                    self.audio.stop()
                }
            }
        }
        alertsWatch = model.$alerts.sink { [weak self] alerts in
            DispatchQueue.main.async { self?.alertsChanged(alerts) }
        }
        cfgWatch = model.$cfg.sink { [weak self] cfg in
            DispatchQueue.main.async { self?.applyConfig(cfg) }
        }
    }

    private func applyConfig(_ cfg: AppConfig) {
        audio.voicePreference = cfg.atmosVoice
        if lastConfigTone != cfg.atmosAlertTone {
            lastConfigTone = cfg.atmosAlertTone
            audio.toneEnabled = cfg.atmosAlertTone
        }
        if shown { relayout() }
    }

    private func alertsChanged(_ incoming: [WxAlert]) {
        guard shown else { return }
        if !incoming.isEmpty {
            let sorted = Weather.sortedAlerts(incoming)
            state.alerts = sorted
            state.expired = false
            if state.selectedID == nil || !sorted.contains(where: { $0.id == state.selectedID }) {
                state.selectedID = sorted.first?.id
            }
        } else if !state.alerts.isEmpty {
            state.expired = true
        }
    }

    private func show(_ open: Bool) {
        guard open else {
            audio.stop()
            guard shown else { return }
            shown = false
            window.close { [weak self] in
                self?.state.drawn = false
                self?.state.alerts = []
                self?.state.expired = false
            }
            return
        }

        let sorted = Weather.sortedAlerts(model.alerts)
        if !sorted.isEmpty {
            state.alerts = sorted
            state.expired = false
            if state.selectedID == nil || !sorted.contains(where: { $0.id == state.selectedID }) {
                state.selectedID = sorted.first?.id
            }
        } else if state.alerts.isEmpty {
            state.isOpen = false
            return
        }

        shown = true
        state.drawn = true
        relayout()
        window.open(focus: true)
    }

    func relayout() {
        guard shown, let hostFrame = host?.frame,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(hostFrame) }) ?? NSScreen.main else { return }
        let s = CGFloat(model.cfg.scale)
        let win = window.cover(from: hostFrame.maxX, on: screen)
        let anchor = slot.frame?.midY ?? (hostFrame.maxY - 220 * s)
        let size = CGSize(width: Self.panelSize.width * s, height: Self.panelSize.height * s)
        let rect = TodoGeometry.detailRect(anchorY: anchor, x: win.minX + FlyoutWindow.connector * s, size: size, bounds: win)
        state.scale = s
        state.anchorY = win.maxY - anchor
        state.panelRect = CGRect(x: rect.minX - win.minX, y: win.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}
