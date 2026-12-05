import AppKit
import Combine

// Puts COMMS together for the app: the services, the hotkey, the row and flyout windows, and Spotify's
// pause while you talk. Follows config.json: turning `dax.enabled` off unregisters the hotkey and hides it all.

@MainActor
final class CommsController {
    let comms: CommsModel
    let flyout = CommsFlyoutState()
    /// Dax's voice, for the flyout's spectrum; separate from the AUDIO section's Spotify monitor.
    let spectrum = SpectrumMonitor()
    private let app: Model
    private let speech: MLXAudio
    private let runner: ClaudeRunner
    private let recorder = MicRecorder()
    private let hotkey = GlobalHotkey()
    private let slot: CommsSlotWindow
    private var flyoutWindow: CommsFlyoutWindow?
    private var watch: AnyCancellable?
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
        slot = CommsSlotWindow(model: app, comms: comms, flyout: flyout)
        hotkey.onPress = { [weak comms] in comms?.hotkeyPressed() }
        hotkey.onRelease = { [weak comms] in comms?.hotkeyReleased() }
        comms.onAudioFocus = { [weak self] on in self?.audioFocus(on) }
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

    /// Once the panel window exists: place the row and follow config changes.
    func attach(host: NSWindow) {
        slot.host = host
        flyoutWindow = CommsFlyoutWindow(model: app, comms: comms, state: flyout, slot: slot, spectrum: spectrum)
        apply(app.cfg.dax)
        // @Published fires before the value is stored: use the value handed over.
        watch = app.$cfg.map(\.dax).removeDuplicates().sink { [weak self] dax in
            DispatchQueue.main.async { self?.apply(dax) }
        }
    }

    func place() { slot.place() }

    var enabled: Bool { app.cfg.dax.enabled }
    var hotkeyDisplay: String? { hotkey.spec?.display }

    private func apply(_ cfg: DaxConfig) {
        guard cfg != applied else { return }
        let wasEnabled = applied?.enabled ?? false
        applied = cfg
        comms.config = cfg
        speech.config = cfg
        runner.config = cfg
        recorder.maxSeconds = cfg.maxRecordSeconds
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
