import AppKit
import Combine

// Puts COMMS together for the app: the services, the hotkey, the row, the flyout and side panel windows, the
// visualizer driver they share, and Spotify's pause while you talk. Follows config.json: `dax.display` picks
// which surface follows `isOpen`, and turning `dax.enabled` off unregisters the hotkey and hides it all.

@MainActor
final class CommsController {
    let comms: CommsModel
    let flyout = CommsFlyoutState()
    /// Dax's voice, for the flyout's spectrum and the visualizers; separate from the AUDIO section's Spotify monitor.
    let spectrum = SpectrumMonitor()
    /// One, shared by both surfaces: the side panel's VOICE and the flyout strip's small visualizer.
    let viz: VizDriver
    private let app: Model
    private let speech: MLXAudio
    private let runner: ClaudeRunner
    private let recorder = MicRecorder()
    private let hotkey = GlobalHotkey()
    private let slot: CommsSlotWindow
    private var flyoutWindow: CommsFlyoutWindow?
    private let sidePanelState = CommsSidePanelState()
    private var sidePanel: CommsSidePanelWindow?
    private var sidePanelShown = false
    private var watch: AnyCancellable?
    private var openWatch: AnyCancellable?
    private var stateWatch: AnyCancellable?
    /// What the side panel's float rule last saw: shown or not, and her state (as handed over by its publish).
    private var floatOpen = false
    private var floatState = CommsState.standby
    /// The side panel floats until this, after her turn ends or it opens while she's idle; one item re-checks then.
    private var lingerUntil: Date?
    private var lingerWork: DispatchWorkItem?
    private var applied: DaxConfig?
    /// Spotify was playing when you started talking, so it plays again after.
    private var resumeSpotify = false

    init(app: Model) {
        self.app = app
        let cfg = app.cfg.dax
        speech = MLXAudio(config: cfg)
        runner = ClaudeRunner(config: cfg)
        comms = CommsModel(config: cfg, speech: speech, agent: runner, recorder: recorder,
                           player: VoicePlayer(spectrum: spectrum))
        viz = VizDriver(comms: comms, spectrum: spectrum)
        slot = CommsSlotWindow(model: app, comms: comms, flyout: flyout)
        hotkey.onPress = { [weak comms] in comms?.hotkeyPressed() }
        hotkey.onRelease = { [weak comms] in comms?.hotkeyReleased() }
        comms.onAudioFocus = { [weak self] on in self?.audioFocus(on) }
        // DOCK ▸ and ◂ POP OUT write dax.display, as the menu does; apply() then moves her.
        comms.onSwitchDisplay = { [weak self] display in
            AppConfig.setDax("display", "\"\(display.rawValue)\"")
            self?.app.tick()
        }
        comms.briefing = { [weak app] in app.map { Self.briefing($0).text } }
    }

    /// The panel as it is now, for the top of her message. A section that's off, or a calendar Ready Room
    /// can't read, is left out rather than shown empty.
    private static func briefing(_ app: Model) -> DaxBriefing {
        let cfg = app.cfg
        return DaxBriefing(now: Date(),
                           station: cfg.atmosEnabled ? app.station : nil,
                           forecast: cfg.atmosEnabled ? app.forecast : nil,
                           alerts: cfg.atmosEnabled ? app.alerts : [],
                           units: DaxBriefing.Units(config: cfg),
                           events: app.calendar.hasAccess
                               ? app.events.map { DaxBriefing.Event(title: $0.title, start: $0.start, end: $0.end, allDay: $0.allDay) }
                               : nil,
                           eventDays: cfg.agendaDays,
                           tasks: cfg.tasksEnabled ? app.todos.list.items : nil,
                           hour24: cfg.hour24)
    }

    /// Once the panel window exists: place the row, make both surfaces, and follow config changes.
    func attach(host: NSWindow) {
        slot.host = host
        let flyoutWindow = CommsFlyoutWindow(model: app, comms: comms, state: flyout, slot: slot, spectrum: spectrum, viz: viz)
        flyoutWindow.onShownChange = { [weak self] in self?.updateViz() }
        self.flyoutWindow = flyoutWindow
        let sidePanel = CommsSidePanelWindow(state: sidePanelState,
                                             content: CommsSidePanelRoot(model: app, comms: comms, state: sidePanelState, viz: viz))
        // Esc puts the panel away; a turn in progress carries on.
        sidePanel.onCancel = { [weak comms] in comms?.hide() }
        self.sidePanel = sidePanel
        // The row's only move hook: the flyout follows the row, and the side panel the column's screen and scale.
        slot.onMove = { [weak self] in
            guard let self else { return }
            self.flyoutWindow?.relayout()
            self.syncSurfaces(open: self.comms.isOpen)
        }
        floatState = comms.state
        apply(app.cfg.dax)
        // @Published fires before the value is stored: use the value handed over.
        watch = app.$cfg.map(\.dax).removeDuplicates().sink { [weak self] dax in
            DispatchQueue.main.async { self?.apply(dax) }
        }
        openWatch = comms.$isOpen.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.syncSurfaces(open: open) }
        }
        // The side panel's float rule follows her state as well as whether it's shown.
        stateWatch = comms.$state.removeDuplicates().sink { [weak self] state in
            DispatchQueue.main.async { self?.refloat(state: state) }
        }
    }

    func place() { slot.place() }

    var enabled: Bool { app.cfg.dax.enabled }
    var hotkeyDisplay: String? { hotkey.spec?.display }

    private func apply(_ cfg: DaxConfig) {
        guard cfg != applied else { return }
        let wasEnabled = applied?.enabled ?? false
        applied = cfg
        // `config` isn't @Published: the views that read it (the row, the strip, VOICE) look again.
        comms.objectWillChange.send()
        comms.config = cfg
        speech.config = cfg
        runner.config = cfg
        recorder.maxSeconds = cfg.maxRecordSeconds
        // The display mode, the visualizer or COMMS itself may have changed: put her where the config says.
        flyoutWindow?.sync()
        syncSurfaces(open: comms.isOpen)
        guard cfg.enabled else {
            hotkey.unregister()
            comms.close()
            comms.hotkeyHint = nil
            comms.standbyNote = nil
            return
        }
        registerHotkey(cfg.hotkey)
        if !wasEnabled { checkSpeechServer() }
    }

    /// Shows the surface that matches `open` and `dax.display`, hides the other, and keeps the viz driver
    /// active only while a shown surface draws a visualizer. `open` is the value an `isOpen` publish handed
    /// over, or `comms.isOpen` when called outside one. The flyout window follows `isOpen` itself.
    private func syncSurfaces(open: Bool) {
        guard let sidePanel else { return }
        if open, app.showComms, comms.config.display == .panel, let screen = columnScreen {
            // Never takes the keyboard, so the hotkey doesn't pull focus from the app you're typing in. Called on
            // every move, config change and isOpen publish; a repeat at the same place and scale does nothing.
            sidePanel.show(on: screen, scale: CGFloat(app.cfg.scale))
            sidePanelShown = true
        } else {
            sidePanel.hide()
            sidePanelShown = false
        }
        refloat(state: floatState)
        updateViz()
    }

    // MARK: Side panel float

    /// Re-applies the side panel's float rule (CommsSidePanelFloat) after it shows or hides, or her state changes.
    /// It floats over the app you're in, without taking its keyboard, while she's live and for the linger after.
    /// `state` is the value her state's publish handed over, or the last one seen.
    private func refloat(state: CommsState) {
        let open = sidePanelShown
        if !open || state.isLive {
            cancelLinger()
        } else if CommsSidePanelFloat.startsLinger(wasOpen: floatOpen, isOpen: open, previous: floatState, state: state) {
            startLinger()
        }
        floatOpen = open
        floatState = state
        applyFloat()
    }

    private func applyFloat() {
        sidePanel?.floatsUnfocused = CommsSidePanelFloat.floats(state: floatState, isOpen: floatOpen,
                                                                lingerUntil: lingerUntil, now: Date())
    }

    private func startLinger() {
        cancelLinger()
        let seconds = comms.config.autoCloseSeconds
        guard seconds > 0 else { return }
        lingerUntil = Date().addingTimeInterval(seconds)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // The deadline has passed: clear it, rather than count on the wall clock agreeing with the timer.
                self.lingerUntil = nil
                self.lingerWork = nil
                self.applyFloat()
            }
        }
        lingerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelLinger() {
        lingerWork?.cancel()
        lingerWork = nil
        lingerUntil = nil
    }

    /// The screen the COMMS row is on, else the main one.
    private var columnScreen: NSScreen? {
        guard let row = slot.frame else { return NSScreen.main }
        return NSScreen.screens.first { $0.frame.intersects(row) } ?? NSScreen.main
    }

    /// The side panel always draws the visualizer; the flyout's strip only with `visualizerInFlyout`.
    private func updateViz() {
        let flyoutDraws = flyoutWindow?.shown == true && comms.config.visualizerInFlyout
        viz.setActive(sidePanelShown || flyoutDraws)
    }

    private func registerHotkey(_ text: String) {
        guard let spec = HotkeySpec(text) else {
            hotkey.unregister()
            comms.hotkeyHint = nil
            comms.standbyNote = "HOTKEY \"\(text.uppercased())\" NOT UNDERSTOOD"
            return
        }
        if hotkey.spec?.keyCode == spec.keyCode, hotkey.spec?.modifiers == spec.modifiers { return }
        if hotkey.register(spec) {
            comms.hotkeyHint = spec.display
            if comms.standbyNote?.hasPrefix("HOTKEY") == true { comms.standbyNote = nil }
        } else {
            comms.hotkeyHint = nil
            comms.standbyNote = "\(spec.display) IS TAKEN · SET dax.hotkey"
        }
    }

    /// A word on the panel at launch if mlx-audio isn't running, rather than at the first failed turn.
    private func checkSpeechServer() {
        Task { [weak self] in
            guard let self else { return }
            let up = await speech.isUp()
            if !up, comms.standbyNote == nil { comms.standbyNote = CommsModel.offlineNote }
        }
    }

    /// Spotify pauses while you talk and she answers, and plays again after, if it was playing.
    private func audioFocus(_ on: Bool) {
        guard app.cfg.dax.pauseSpotify, app.spotifyRunning else {
            resumeSpotify = false
            return
        }
        if on {
            guard app.spotify?.state == .playing else { return }
            resumeSpotify = true
            app.spotifyCommand(.pause)
        } else if resumeSpotify {
            resumeSpotify = false
            app.spotifyCommand(.play)
        }
    }
}
