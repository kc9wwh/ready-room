import AppKit
import Combine

// Puts COMMS together for the app: the services, the hotkey, the row, the flyout and side panel windows, the
// visualizer driver they share, and media volume ducking while you talk. Follows config.json: `dax.display` picks
// which surface follows `isOpen`, and turning `dax.enabled` off unregisters the hotkey and hides it all.

@MainActor
final class CommsController {
    let comms: CommsModel
    let flyout = CommsFlyoutState()
    /// Dax's voice, for the flyout's spectrum and the visualizers; separate from the AUDIO section's Spotify monitor.
    let spectrum = SpectrumMonitor()
    /// One, shared by both surfaces: the side panel's VOICE and the flyout strip's small visualizer.
    let viz: VizDriver
    /// The away missions: their cards, runs and questions.
    let missions: MissionControl
    let debrief: DebriefModel
    /// The ops sub-panel: dispatch receipts, structured relays, and the unified approval queue.
    let daxPanel = DaxPanelModel()
    /// System telemetry for the DIAG section in the side panel.
    let specs = SystemSpecsModel()
    let debriefViz: VizDriver
    private let missionRunner: MissionRunner
    private let missionServer: MissionServer
    private var missionsStarted = false
    /// The side panel is out for the mission cards alone (the light in flyout mode) until it's put away.
    private var missionsShowing = false
    private let app: Model
    private let speech: MLXAudio
    private let runner: ClaudeRunner
    private let recorder = MicRecorder()
    private let hotkey = GlobalHotkey()
    private enum HotkeyTarget { case comms, debrief }
    private var hotkeyTarget: HotkeyTarget?
    private let slot: CommsSlotWindow
    private var flyoutWindow: CommsFlyoutWindow?
    private let sidePanelState = CommsSidePanelState()
    private var sidePanel: CommsSidePanelWindow?
    private var sidePanelShown = false
    private weak var hostWindow: NSWindow?
    private let debriefPanelState = CommsSidePanelState()
    private var debriefWindow: CommsSidePanelWindow?
    private var debriefSlot: PopoutSlot?
    private var debriefShown = false
    private let daxPanelState = CommsSidePanelState()
    private var daxPanelWindow: CommsSidePanelWindow?
    private var daxOpsSlot: PopoutSlot?
    private var daxPanelShown = false
    /// The one TUI pane: every shell tab lives in this flyout, sharing its window and pin.
    private var terminalFlyout: TerminalFlyoutWindow?
    /// The pane's state, mirrored onto the QUICK pill.
    private var terminalSessions = QuickTerminalSessions()
    private var missionLogsFlyout: MissionLogsFlyoutWindow?
    private var terminalFocusWatch: AnyCancellable?
    private var watch: AnyCancellable?
    private var layoutWatch: AnyCancellable?
    private var openWatch: AnyCancellable?
    private var stateWatch: AnyCancellable?
    private var debriefOpenWatch: AnyCancellable?
    private var debriefStateWatch: AnyCancellable?
    private var daxOpenWatch: AnyCancellable?
    private var approvalWatch: AnyCancellable?
    private var focusWatch: AnyCancellable?
    private var specsWatch: AnyCancellable?
    /// What the side panel's float rule last saw: shown or not, and her state (as handed over by its publish).
    private var floatOpen = false
    private var floatState = CommsState.standby
    /// The side panel floats until this, after her turn ends or it opens while she's idle; one item re-checks then.
    private var lingerUntil: Date?
    private var lingerWork: DispatchWorkItem?
    private var debriefFloatOpen = false
    private var debriefFloatState = DebriefState.standby
    private var debriefLingerUntil: Date?
    private var debriefLingerWork: DispatchWorkItem?
    private var opsFloatOpen = false
    private var opsHadApprovals = false
    private var opsPayloadID: String?
    private var opsLingerUntil: Date?
    private var opsLingerWork: DispatchWorkItem?
    /// Lowers or restores Plex Web volume in VideoWindow while COMMS or Weather audio has focus.
    var onDuckVideo: ((Bool, Double) -> Void)?
    /// Called when Dax or an away team leader begins a voice turn.
    var onVoiceStarts: (() -> Void)?
    private var audioFocusSources: Set<String> = []
    private var applied: DaxConfig?
    /// Tracks Spotify's pre-duck volume while COMMS is listening or speaking.
    private var spotifyDuck = SpotifyDuckState()
    /// mlx-audio's state and her models' warm-up (SpeechWarmup).
    private var serverWatch = SpeechServerWatch()
    private var nextLook: DispatchWorkItem?
    private var nextLookDue: Date?
    private var looking = false
    private var wakeObserver: NSObjectProtocol?
    private var noteWatch: AnyCancellable?

    init(app: Model) {
        self.app = app
        let cfg = app.cfg.dax
        speech = MLXAudio(config: cfg)
        runner = ClaudeRunner(config: cfg)
        let voicesDir = Bundle.main.resourceURL?.appendingPathComponent("Voices", isDirectory: true)
        let leaderVoices = voicesDir.map { LeaderVoices.load(directory: $0) } ?? []
        // The runner asks the server for each run's config; the server needs the control, which needs the runner.
        let serverRef = WeakRef<MissionServer>()
        missionRunner = MissionRunner(config: cfg, missionConfig: { serverRef.value?.missionConfig(for: $0) })
        missions = MissionControl(agent: missionRunner, store: .standard, root: cfg.workdir + "/missions", voices: leaderVoices)
        missions.allowExtra = cfg.allowExtra
        missionServer = MissionServer(control: missions, panel: daxPanel)
        serverRef.value = missionServer
        let player = VoicePlayer(spectrum: spectrum)
        comms = CommsModel(config: cfg, speech: speech, agent: runner, recorder: recorder, player: player)
        viz = VizDriver(comms: comms, spectrum: spectrum)
        debrief = DebriefModel(
            missions: missions,
            speech: speech,
            voiceFor: { [speech] leader in
                LeaderSpeech(base: speech, profile: LeaderVoices.profile(for: leader?.voice, in: leaderVoices))
            },
            recorder: recorder,
            player: player,
            otherVoiceBusy: { [weak comms] in comms?.state.isLive == true }
        )
        debriefViz = VizDriver(
            mode: debrief.$state.map(VizMode.init).eraseToAnyPublisher(),
            initial: VizMode(debrief.state),
            level: { [weak debrief] in debrief?.level ?? 0 },
            spectrum: spectrum
        )
        slot = CommsSlotWindow(model: app, comms: comms, flyout: flyout, missions: missions)
        hotkey.onPress = { [weak self] in
            guard let self else { return }
            if self.debrief.openID != nil {
                self.hotkeyTarget = .debrief
                self.debrief.hotkeyPressed()
            } else {
                self.hotkeyTarget = .comms
                self.comms.hotkeyPressed()
            }
        }
        hotkey.onRelease = { [weak self] in
            guard let self else { return }
            let target = self.hotkeyTarget ?? (self.debrief.openID != nil ? .debrief : .comms)
            self.hotkeyTarget = nil
            switch target {
            case .debrief: self.debrief.hotkeyReleased()
            case .comms: self.comms.hotkeyReleased()
            }
        }
        comms.onAudioFocus = { [weak self] on in self?.setAudioFocus(on, source: "comms") }
        debrief.onAudioFocus = { [weak self] on in self?.setAudioFocus(on, source: "debrief") }
        debrief.onTurnStarts = { [weak self] in
            self?.comms.yieldVoice()
            self?.onVoiceStarts?()
        }
        comms.onTurnStarts = { [weak self] in
            self?.debrief.yield()
            self?.onVoiceStarts?()
        }
        // DOCK ▸ and ◂ POP OUT write dax.display, as the menu does; apply() then moves her.
        comms.onSwitchDisplay = { [weak self] display in
            AppConfig.setDax("display", "\"\(display.rawValue)\"")
            self?.app.tick()
        }
        comms.briefing = { [weak app, weak missions] in
            guard let app else { return nil }
            var briefing = Self.briefing(app)
            if let missions {
                briefing.missions = missions.briefingLines()
                missions.markReported()
            }
            return briefing.text
        }
        comms.onOpenMissions = { [weak self] in self?.openMissions() }
        comms.onHide = { [weak self] in
            guard let self, self.missionsShowing else { return }
            self.missionsShowing = false
            self.syncSurfaces(open: self.comms.isOpen)
        }
        startMissions(cfg)
    }

    /// The row's mission light: shows the side panel, even in flyout mode, where it stays until it's put away.
    func openMissions() {
        if comms.isPanelMode {
            if !comms.isOpen { comms.togglePanel() }
        } else {
            missionsShowing = true
            syncSurfaces(open: comms.isOpen)
        }
    }

    /// Typed input for Dax: opens the right COMMS surface and starts a normal text turn.
    func sendText(_ text: String) {
        comms.sendText(text)
    }

    /// Her mission tools, once COMMS is on. If the server can't start, she runs without them.
    private func startMissions(_ cfg: DaxConfig) {
        guard cfg.enabled, !missionsStarted else { return }
        missionsStarted = true
        do {
            runner.missionsConfig = try missionServer.start()
        } catch {
            runner.missionsConfig = nil
            NSLog("Ready Room: away missions are off; the mission server didn't start: %@", error.localizedDescription)
        }
    }

    /// Quitting: open mission questions get a no, runs stop, and the server closes.
    func shutdown() {
        specs.shutdown()
        closeTerminals()
        closeMissionLogs()
        missions.shutdown()
        missionServer.stop()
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
        self.hostWindow = host
        slot.host = host
        let flyoutWindow = CommsFlyoutWindow(model: app, comms: comms, state: flyout, slot: slot, spectrum: spectrum, viz: viz)
        flyoutWindow.onShownChange = { [weak self] in self?.updateViz() }
        self.flyoutWindow = flyoutWindow
        let sidePanel = CommsSidePanelWindow(
            state: sidePanelState,
            content: CommsSidePanelRoot(model: app, comms: comms, state: sidePanelState, viz: viz,
                                        missions: missions, debrief: debrief, specs: specs, daxPanel: daxPanel, layer: .content,
                                        onQuickTerminal: { [weak self] in self?.openTerminal() },
                                        onMissionLogs: { [weak self] in self?.openMissionLogs() },
                                        onOpenMissionLog: { [weak self] path in self?.openMissionLog(path) }),
            glass: CommsSidePanelRoot(model: app, comms: comms, state: sidePanelState, viz: viz,
                                      missions: missions, debrief: debrief, specs: specs, daxPanel: daxPanel, layer: .underlay,
                                      onQuickTerminal: { [weak self] in self?.openTerminal() },
                                      onMissionLogs: { [weak self] in self?.openMissionLogs() },
                                      onOpenMissionLog: { [weak self] path in self?.openMissionLog(path) }),
            width: CGFloat(app.cfg.width),
            frame: { [weak self] screen, visible, scale in
                self?.sidePanelFrame(screen: screen, visible: visible, scale: scale)
                    ?? CommsSidePanelMetrics.frame(in: visible, scale: scale)
            }
        )
        // Esc puts the panel away; a turn in progress carries on.
        sidePanel.onCancel = { [weak comms] in comms?.hide() }
        self.sidePanel = sidePanel
        let debriefWindow = CommsSidePanelWindow(
            state: debriefPanelState,
            content: DebriefDisplayRoot(model: app, comms: comms, debrief: debrief, state: debriefPanelState,
                                        sidePanelState: sidePanelState, missions: missions, viz: debriefViz,
                                        layer: .content),
            glass: DebriefDisplayRoot(model: app, comms: comms, debrief: debrief, state: debriefPanelState,
                                      sidePanelState: sidePanelState, missions: missions, viz: debriefViz,
                                      layer: .underlay),
            width: DebriefMetrics.windowWidth,
            frame: { [weak self] screen, visible, scale in
                if let slot = self?.debriefSlot {
                    return DebriefMetrics.popoutWindowFrame(for: slot, scale: scale)
                }
                let panel = self?.sidePanelFrame(screen: screen, visible: visible, scale: scale)
                    ?? CommsSidePanelMetrics.frame(in: visible, scale: scale)
                return DebriefMetrics.frame(panel: panel, visible: visible, scale: scale)
            }
        )
        debriefWindow.growPhases = true
        debriefWindow.onCancel = { [weak debrief] in debrief?.close() }
        debriefWindow.onHidden = { [weak debrief] in debrief?.didHide() }
        self.debriefWindow = debriefWindow
        let daxPanelWindow = CommsSidePanelWindow(
            state: daxPanelState,
            content: daxPanelRoot(.content),
            glass: daxPanelRoot(.underlay),
            width: DaxPanelMetrics.windowWidth,
            frame: { [weak self] screen, visible, scale in
                if let slot = self?.daxOpsSlot {
                    return DebriefMetrics.popoutWindowFrame(for: slot, scale: scale)
                }
                let panel = self?.sidePanelFrame(screen: screen, visible: visible, scale: scale)
                    ?? CommsSidePanelMetrics.frame(in: visible, scale: scale)
                return DaxPanelMetrics.frame(panel: panel, visible: visible, scale: scale)
            }
        )
        daxPanelWindow.growPhases = true
        daxPanelWindow.onCancel = { [weak daxPanel] in daxPanel?.close() }
        self.daxPanelWindow = daxPanelWindow
        // New panel content is filed under the exchange in flight, for its LOG pill.
        daxPanel.messageID = { [weak comms] in comms?.currentExchange }
        // ALWAYS ALLOW on a mission card or its debrief: save the rule once the question is approved.
        missions.onAlwaysAllow = { [weak self] request in self?.saveAllow(request) }
        // The row's only move hook: the flyout follows the row, and the side panel the column's screen and scale.
        slot.onMove = { [weak self] in
            guard let self else { return }
            self.updatePopoutStrip()
            self.flyoutWindow?.relayout()
            self.syncSurfaces(open: self.comms.isOpen)
            self.relayoutTerminal()
            self.relayoutMissionLogs()
        }
        floatState = comms.state
        apply(app.cfg.dax)
        // @Published fires before the value is stored: use the value handed over.
        watch = app.$cfg.map(\.dax).removeDuplicates().sink { [weak self] dax in
            DispatchQueue.main.async { self?.apply(dax) }
        }
        layoutWatch = app.$cfg.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.updatePopoutStrip()
                self.syncSurfaces(open: self.comms.isOpen)
                self.relayoutTerminal()
                self.relayoutMissionLogs()
            }
        }
        openWatch = comms.$isOpen.removeDuplicates().sink { [weak self] open in
            DispatchQueue.main.async { self?.syncSurfaces(open: open) }
        }
        // Every install relaunches the app: a docked panel that was out comes back.
        comms.restorePanel()
        // The side panel's float rule follows her state as well as whether it's shown.
        stateWatch = comms.$state.removeDuplicates().sink { [weak self] state in
            DispatchQueue.main.async { self?.refloat(state: state) }
        }
        debriefOpenWatch = debrief.$openID.removeDuplicates().sink { [weak self] openID in
            DispatchQueue.main.async { self?.syncDebrief(openID: openID) }
        }
        debriefStateWatch = debrief.$state.removeDuplicates().sink { [weak self] state in
            DispatchQueue.main.async { self?.refloatDebrief(open: self?.sidePanelShown == true && self?.debrief.openID != nil, state: state) }
        }
        focusWatch = Publishers.Merge3(sidePanelState.$focused, debriefPanelState.$focused, daxPanelState.$focused).sink { [weak self] _ in
            DispatchQueue.main.async { self?.applyFloat() }
        }
        specsWatch = Publishers.CombineLatest(
            sidePanelState.$onScreen.removeDuplicates(),
            app.$cfg.map(\.specs).removeDuplicates()
        ).sink { [weak self] onScreen, specsConfig in
            DispatchQueue.main.async { self?.specs.setActive(onScreen, config: specsConfig) }
        }
        daxOpenWatch = Publishers.CombineLatest3(
            daxPanel.$isOpen.removeDuplicates(),
            daxPanel.$payload.map { $0?.id }.removeDuplicates(),
            daxPanel.$pendingApprovals.map(\.isEmpty).removeDuplicates()
        ).sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncDaxPanel() }
        }
        // A new or resolved approval, from Dax or a mission: rebuild the queue once the value is stored.
        approvalWatch = Publishers.Merge3(
            comms.$state.map { _ in () },
            missions.$missions.map { _ in () },
            missions.$questions.map { _ in () }
        ).sink { [weak self] in
            DispatchQueue.main.async { self?.syncApprovals() }
        }
        // A turn that found mlx-audio down: look again soon, so the note clears when it's back.
        noteWatch = comms.$standbyNote.removeDuplicates().sink { [weak self] note in
            guard note == CommsModel.offlineNote else { return }
            DispatchQueue.main.async { self?.scheduleLook(after: SpeechServerWatch.downInterval) }
        }
        // mlx-audio may have restarted, or dropped her models, while the Mac slept.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.serverWatch.woke()
                self.scheduleLook(after: Self.wakeDelay)
            }
        }
    }

    /// After wake, mlx-audio gets a moment to come back before the look.
    private static let wakeDelay: TimeInterval = 5

    func place() {
        slot.place()
        updatePopoutStrip()
    }

    var sidePanelScreenFrame: CGRect? {
        guard sidePanelShown, let screen = columnScreen else { return nil }
        return sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: CGFloat(app.cfg.scale))
    }

    private func updatePopoutStrip() {
        guard let screen = columnScreen else { return }
        let scale = CGFloat(app.cfg.scale)
        let leftFrame = hostWindow?.frame ?? slot.frame ?? .zero
        app.popouts.updateStrip(leftColumn: leftFrame, rightComms: sidePanelScreenFrame,
                                visible: screen.visibleFrame, scale: scale)
    }

    var enabled: Bool { app.cfg.dax.enabled }
    var hotkeyDisplay: String? { hotkey.spec?.display }

    private func apply(_ cfg: DaxConfig) {
        guard cfg != applied else { return }
        let wasEnabled = applied?.enabled ?? false
        let speechChanged = applied.map { $0.mlxAudioURL != cfg.mlxAudioURL || SpeechWarmup.wanted($0) != SpeechWarmup.wanted(cfg)
            || $0.preload != cfg.preload } ?? true
        applied = cfg
        // `config` isn't @Published: the views that read it (the row, the strip, VOICE) look again.
        comms.objectWillChange.send()
        comms.config = cfg
        speech.config = cfg
        runner.config = cfg
        missionRunner.config = cfg
        missions.allowExtra = cfg.allowExtra
        startMissions(cfg)
        if cfg.display == .panel || !cfg.enabled { missionsShowing = false }
        recorder.maxSeconds = cfg.maxRecordSeconds
        // The display mode, the visualizer or COMMS itself may have changed: put her where the config says.
        flyoutWindow?.sync()
        syncSurfaces(open: comms.isOpen)
        guard cfg.enabled else {
            nextLook?.cancel()
            nextLook = nil
            hotkey.unregister()
            comms.close()
            debrief.close()
            daxPanel.clear()
            comms.hotkeyHint = nil
            comms.standbyNote = nil
            return
        }
        registerHotkey(cfg.hotkey)
        if !wasEnabled || speechChanged { lookAtSpeechServer() }
    }

    /// The QUICK TUI pill: opens the pane, restores it, or shrinks it. Its tabs keep running either way.
    private func openTerminal() {
        guard let screen = columnScreen,
              let tuiCenter = sidePanelState.tuiAnchorY else { return }
        updatePopoutStrip()
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let screenY = panel.maxY - tuiCenter * scale
        // The pane is gone only when its last tab ended; never restore a dead one.
        if terminalFlyout == nil { terminalSessions.ended() }
        switch terminalSessions.tap() {
        case .minimize:
            // Showing already: this tap shrinks the panel back into the sidebar; every tab keeps running.
            terminalFlyout?.minimize()
        case .restore:
            if terminalFlyout?.open(commsPanel: panel, tuiAnchorY: screenY, on: screen) != true {
                terminalSessions.minimized()
            }
        case .start:
            let flyout = makeTerminalFlyout()
            terminalFlyout = flyout
            if !flyout.open(commsPanel: panel, tuiAnchorY: screenY, on: screen) {
                terminalFlyout = nil
                terminalSessions.ended()
            }
        }
        syncQuickTerminals()
    }

    /// The pane is made once and kept until its last tab ends: CLOSE, ⌘W on the last tab, exit, or shutdown.
    private func makeTerminalFlyout() -> TerminalFlyoutWindow {
        let flyout = TerminalFlyoutWindow(model: app)
        flyout.onFocusChange = { [weak self] _ in self?.applyFloat() }
        flyout.onPinChange = { [weak self] _ in self?.applyFloat() }
        flyout.onMinimize = { [weak self] in
            self?.terminalSessions.minimized()
            self?.syncQuickTerminals()
            self?.applyFloat()
        }
        flyout.onTabsChange = { [weak self] count in
            self?.terminalSessions.setTabCount(count)
            self?.syncQuickTerminals()
        }
        flyout.onClose = { [weak self, weak flyout] in
            guard let self, let flyout, self.terminalFlyout === flyout else { return }
            self.terminalFlyout = nil
            self.terminalSessions.ended()
            self.syncQuickTerminals()
            self.applyFloat()
        }
        return flyout
    }

    /// Ends every shell tab, wherever the pane is. Only closing or shutdown does this.
    private func closeTerminals() {
        let flyout = terminalFlyout
        terminalFlyout = nil
        flyout?.terminate()
        terminalSessions = QuickTerminalSessions()
        syncQuickTerminals()
        applyFloat()
    }

    /// The sidebar is going away, or another surface takes the slot: shrink the pane, keep its tabs running.
    private func minimizeTerminals() {
        terminalFlyout?.minimize()
        terminalSessions.minimized()
        syncQuickTerminals()
        applyFloat()
    }

    /// Mirrors the pane's state onto the QUICK pill; the side panel's content and glass both read it.
    private func syncQuickTerminals() {
        sidePanelState.quickTerminal = terminalSessions.status
        sidePanelState.quickTerminalTabs = terminalSessions.tabCount
    }

    private func relayoutTerminal() {
        guard let screen = columnScreen,
              let tuiCenter = sidePanelState.tuiAnchorY,
              let terminalFlyout, terminalFlyout.isOpen else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let screenY = panel.maxY - tuiCenter * scale
        terminalFlyout.relayout(commsPanel: panel, tuiAnchorY: screenY, on: screen)
    }

    /// The MISSION LOGS pop-out: compact, opening leftward from the COMMS panel, anchored to its button. A second
    /// tap puts it away.
    private func openMissionLogs() {
        guard let target = missionLogsTarget() else { return }
        target.flyout.toggle(commsPanel: target.panel, anchorY: target.anchor, on: target.screen)
    }

    /// A DRAFT link's markdown, shown in the MISSION LOGS reader instead of Finder.
    private func openMissionLog(_ path: String) {
        guard let target = missionLogsTarget() else { return }
        target.flyout.open(path: path, commsPanel: target.panel, anchorY: target.anchor, on: target.screen)
    }

    /// Where the MISSION LOGS pop-out goes, making it when there's no window yet; it takes the left slot.
    private func missionLogsTarget() -> (flyout: MissionLogsFlyoutWindow, panel: CGRect, anchor: CGFloat, screen: NSScreen)? {
        guard let screen = columnScreen else { return nil }
        updatePopoutStrip()
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let anchor = sidePanelState.missionLogsAnchorY.map { panel.maxY - $0 * scale } ?? panel.midY
        if missionLogsFlyout == nil {
            missionLogsFlyout = MissionLogsFlyoutWindow(model: app, root: missions.missionsRoot)
        }
        guard let flyout = missionLogsFlyout else { return nil }
        return (flyout, panel, anchor, screen)
    }

    private func closeMissionLogs() {
        missionLogsFlyout?.close()
    }

    private func relayoutMissionLogs() {
        guard let flyout = missionLogsFlyout, flyout.isOpen,
              let screen = columnScreen,
              let anchor = sidePanelState.missionLogsAnchorY else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        flyout.relayout(commsPanel: panel, anchorY: panel.maxY - anchor * scale, on: screen)
    }

    private func sidePanelFrame(screen: CGRect, visible: CGRect, scale: CGFloat) -> CGRect {
        let cfg = app.cfg
        return CommsSidePanelMetrics.frame(screen: screen, visible: visible, width: CGFloat(cfg.width),
                                           margin: CGFloat(cfg.left), top: CGFloat(cfg.top),
                                           bottom: CGFloat(cfg.bottom), scale: scale)
    }

    /// The ops sub-panel's view tree, drawn once for glass and once for content.
    private func daxPanelRoot(_ layer: GlassLayer) -> DaxPanelRoot {
        DaxPanelRoot(
            model: app, daxPanel: daxPanel, missions: missions, state: daxPanelState, sidePanelState: sidePanelState,
            onApproveDax: { [weak self] in self?.comms.approve() },
            onDenyDax: { [weak self] in self?.comms.deny() },
            onAlwaysAllowDax: { [weak self] in self?.alwaysAllowDax() },
            onApproveMission: { [weak self] id in self?.missions.approve(id: id) },
            onDenyMission: { [weak self] id in self?.missions.deny(id: id) },
            onAlwaysAllowMission: { [weak self] id in self?.alwaysAllowMission(id: id) },
            onCancelMission: { [weak self] id in _ = self?.missions.cancel(id: id) },
            onOpenDebrief: { [weak self] id in self?.debrief.open(id: id) },
            onOpenMissionLog: { [weak self] path in self?.openMissionLog(path) },
            layer: layer
        )
    }

    /// ALWAYS ALLOW on Dax's own question: approve it, then save its rule.
    private func alwaysAllowDax() {
        guard let request = comms.approveAlways() else { return }
        saveAllow(request)
    }

    /// ALWAYS ALLOW on a mission's question: approve it, then save its rule.
    private func alwaysAllowMission(id: String) {
        guard let request = missions.approveAlways(id: id) else { return }
        saveAllow(request)
    }

    /// Saves the exact rules for a question you always-allowed, then answers any other open question they cover.
    private func saveAllow(_ request: PermissionRequest) {
        let saved = AllowRules.rules(for: request)
        guard !saved.isEmpty else { return }
        for rule in saved {
            AppConfig.addDaxAllow(rule) { [weak self] in self?.app.tick(force: true) }
        }
        // The config reload lands a moment later: check with the rules we just saved, not the old list.
        let rules = comms.config.allowExtra + saved
        comms.approveSavedRules(rules)
        missions.approveSavedRules(rules)
    }

    /// Shows the surface that matches `open` and `dax.display`, hides the other, and keeps the viz driver
    /// active only while a shown surface draws a visualizer. `open` is the value an `isOpen` publish handed
    /// over, or `comms.isOpen` when called outside one. The flyout window follows `isOpen` itself.
    private func syncSurfaces(open: Bool) {
        guard let sidePanel else { return }
        if open && comms.config.display == .panel || missionsShowing, app.showComms, let screen = columnScreen {
            sidePanelShown = true
            updatePopoutStrip()
            refloat(state: floatState)
            // Never takes the keyboard, so the hotkey doesn't pull focus from the app you're typing in. Called on
            // every move, config change and isOpen publish; a repeat at the same place and scale does nothing.
            sidePanel.show(on: screen, scale: CGFloat(app.cfg.scale))
        } else {
            sidePanelShown = false
            updatePopoutStrip()
            refloat(state: floatState)
            sidePanel.hide()
            debrief.close()
            daxPanel.close()
            minimizeTerminals()
            closeMissionLogs()
        }
        syncDebrief(openID: debrief.openID)
        syncDaxPanel()
        updateViz()
    }

    private func syncDebrief(openID: String?) {
        guard let debriefWindow else { return }
        let wantShown = sidePanelShown && openID != nil
        guard wantShown, let id = openID, let screen = columnScreen else {
            debriefShown = false
            debriefSlot = nil
            app.popouts.close(.debrief)
            refloatDebrief(open: false, state: debriefFloatState)
            debriefWindow.hide()
            updateViz()
            return
        }
        updatePopoutStrip()
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let anchorY = sidePanelState.missionCardCenters[id].map { panel.maxY - $0 * scale } ?? panel.midY
        let entry = PopoutCoordinator.Entry(
            id: .debrief,
            side: .right,
            anchorY: anchorY,
            preferredSize: CGSize(width: DebriefMetrics.width * scale, height: 640 * scale),
            minSize: CGSize(width: 400 * scale, height: 390 * scale),
            anchorAlign: .fromTop(135 * scale),
            applySlot: { [weak self] popoutSlot in
                guard let self, let win = self.debriefWindow else { return }
                let s = CGFloat(self.app.cfg.scale)
                self.debriefSlot = popoutSlot
                self.debriefPanelState.slotManaged = true
                self.debriefPanelState.connector = popoutSlot.connector
                self.debriefPanelState.connectorAnchorY = (popoutSlot.rect.maxY - popoutSlot.connectorY) / max(s, 0.01)
                if self.debriefShown, let scr = self.columnScreen {
                    win.show(on: scr, scale: s)
                }
            }
        )
        if app.popouts.openOrUpdate(entry) == nil {
            debriefShown = false
            debriefSlot = nil
            refloatDebrief(open: false, state: debriefFloatState)
            debrief.close()
            updateViz()
            return
        }
        debriefShown = true
        refloatDebrief(open: true, state: debriefFloatState)
        debriefWindow.show(on: screen, scale: scale)
        updateViz()
    }

    private func daxOpsAnchorY(panel: CGRect, scale: CGFloat) -> CGFloat {
        if let payload = daxPanel.payload, payload.kind == .dispatch,
           let id = payload.missionIDs.first,
           let cardCenter = sidePanelState.missionCardCenters[id] {
            return panel.maxY - cardCenter * scale
        }
        if let opsCenter = sidePanelState.opsAnchorY {
            return panel.maxY - opsCenter * scale
        }
        return panel.maxY - 220 * scale
    }

    /// Shows or hides the ops sub-panel with its model's open state, beside the side panel.
    private func syncDaxPanel() {
        guard let daxPanelWindow else { return }
        let wantShown = sidePanelShown && daxPanel.isOpen
        guard wantShown, let screen = columnScreen else {
            daxPanelShown = false
            daxOpsSlot = nil
            app.popouts.close(.daxOps)
            daxPanelWindow.hide()
            refloatOps()
            return
        }
        updatePopoutStrip()
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let anchorY = daxOpsAnchorY(panel: panel, scale: scale)
        let hasRichBody = daxPanel.hasPendingApprovals || {
            guard let p = daxPanel.payload else { return false }
            return !p.fields.isEmpty || !p.checklist.isEmpty || !p.items.isEmpty || !p.links.isEmpty || !p.missionIDs.isEmpty
        }()
        let prefH: CGFloat = (hasRichBody ? 460 : 320) * scale
        let entry = PopoutCoordinator.Entry(
            id: .daxOps,
            side: .right,
            anchorY: anchorY,
            preferredSize: CGSize(width: DaxPanelMetrics.width * scale, height: prefH),
            minSize: CGSize(width: 360 * scale, height: 240 * scale),
            anchorAlign: .fromTop(75 * scale),
            applySlot: { [weak self] popoutSlot in
                guard let self, let win = self.daxPanelWindow else { return }
                let s = CGFloat(self.app.cfg.scale)
                self.daxOpsSlot = popoutSlot
                self.daxPanelState.slotManaged = true
                self.daxPanelState.connector = popoutSlot.connector
                self.daxPanelState.connectorAnchorY = (popoutSlot.rect.maxY - popoutSlot.connectorY) / max(s, 0.01)
                if self.daxPanelShown, let scr = self.columnScreen {
                    win.show(on: scr, scale: s)
                }
            }
        )
        if app.popouts.openOrUpdate(entry) == nil {
            daxPanelShown = false
            daxOpsSlot = nil
            daxPanel.close()
            refloatOps()
            return
        }
        daxPanelShown = true
        daxPanelWindow.show(on: screen, scale: scale)
        refloatOps()
    }

    /// Rebuilds the unified approval queue from Dax's state and the missions' questions.
    private func syncApprovals() {
        var dax: PermissionRequest?
        if case .awaitingApproval(let request) = comms.state { dax = request }
        daxPanel.syncApprovals(dax: dax, missions: missions.missions, questions: missions.questions)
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

    private func refloatDebrief(open: Bool, state: DebriefState) {
        if !open || state.isLive {
            cancelDebriefLinger()
        } else if CommsSidePanelFloat.debriefStartsLinger(wasOpen: debriefFloatOpen, isOpen: open,
                                                            previous: debriefFloatState, state: state) {
            startDebriefLinger()
        }
        debriefFloatOpen = open
        debriefFloatState = state
        applyFloat()
    }

    /// Re-applies the ops sub-panel's float rule after it shows or hides, or its content changes.
    private func refloatOps() {
        let open = sidePanelShown && daxPanel.isOpen
        let hasApprovals = daxPanel.hasPendingApprovals
        let payloadID = daxPanel.payload?.id
        if !open || hasApprovals {
            cancelOpsLinger()
        } else if CommsSidePanelFloat.opsPanelStartsLinger(wasOpen: opsFloatOpen, isOpen: open, hadApprovals: opsHadApprovals,
                                                            hasApprovals: hasApprovals, payloadChanged: payloadID != opsPayloadID) {
            startOpsLinger()
        }
        opsFloatOpen = open
        opsHadApprovals = hasApprovals
        opsPayloadID = payloadID
        applyFloat()
    }

    private func applyFloat() {
        let now = Date()
        let sideFloats = CommsSidePanelFloat.floats(state: floatState, isOpen: floatOpen,
                                                    lingerUntil: lingerUntil, now: now)
        let debriefFloats = CommsSidePanelFloat.debriefFloats(isOpen: debriefFloatOpen, state: debriefFloatState,
                                                                lingerUntil: debriefLingerUntil, now: now)
        let opsFloats = CommsSidePanelFloat.opsPanelFloats(isOpen: opsFloatOpen,
                                                          hasPendingApprovals: daxPanel.hasPendingApprovals,
                                                          lingerUntil: opsLingerUntil, now: now)
        let terminalFloat = QuickTerminalFloat.from(focused: terminalFlyout?.isFocused ?? false,
                                                    open: terminalFlyout?.isOpen ?? false,
                                                    pinned: terminalFlyout?.isPinned ?? false)
        let focusFloats = sidePanelState.focused || debriefPanelState.focused || daxPanelState.focused
            || terminalFloat.focused
        let pairFloats = CommsSidePanelFloat.pairFloats(sideFloats: sideFloats, debriefFloats: debriefFloats,
                                                        opsFloats: opsFloats, focusFloats: focusFloats,
                                                        terminalPinned: terminalFloat.pinned)
        sidePanel?.floatsUnfocused = pairFloats
        debriefWindow?.floatsUnfocused = pairFloats
        daxPanelWindow?.floatsUnfocused = pairFloats
    }

    private func startDebriefLinger() {
        cancelDebriefLinger()
        let seconds = comms.config.autoCloseSeconds
        guard seconds > 0 else { return }
        debriefLingerUntil = Date().addingTimeInterval(seconds)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.debriefLingerUntil = nil
                self.debriefLingerWork = nil
                self.applyFloat()
            }
        }
        debriefLingerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelDebriefLinger() {
        debriefLingerWork?.cancel()
        debriefLingerWork = nil
        debriefLingerUntil = nil
    }

    private func startOpsLinger() {
        cancelOpsLinger()
        let seconds = comms.config.autoCloseSeconds
        guard seconds > 0 else { return }
        opsLingerUntil = Date().addingTimeInterval(seconds)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.opsLingerUntil = nil
                self.opsLingerWork = nil
                self.applyFloat()
            }
        }
        opsLingerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelOpsLinger() {
        opsLingerWork?.cancel()
        opsLingerWork = nil
        opsLingerUntil = nil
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
        debriefViz.setActive(sidePanelShown && debrief.openID != nil)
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

    // MARK: mlx-audio and warm-up

    /// Looks at mlx-audio now: shows or clears MLX-AUDIO OFFLINE, loads any of her models it hasn't loaded
    /// (SpeechWarmup), then schedules the next look. At launch, so the first turn isn't slow; and on a poll,
    /// so it notices mlx-audio coming back or restarting.
    private func lookAtSpeechServer() {
        guard comms.config.enabled, !looking else { return }
        nextLook?.cancel()
        nextLook = nil
        looking = true
        Task { [weak self] in
            guard let self else { return }
            let cfg = self.comms.config
            let loaded = await self.speech.loadedModels()
            let step = self.serverWatch.saw(loaded, wanted: SpeechWarmup.wanted(cfg), preload: cfg.preload)
            if step.offline {
                if self.comms.standbyNote == nil { self.comms.standbyNote = CommsModel.offlineNote }
            } else if self.comms.standbyNote == CommsModel.offlineNote {
                self.comms.standbyNote = nil
            }
            for model in step.load {
                let ok = await self.speech.preload(model)
                self.serverWatch.loaded(model, ok: ok)
                if !ok { NSLog("Ready Room: mlx-audio couldn't load \(model)") }
            }
            self.looking = false
            self.scheduleLook(after: step.next)
        }
    }

    /// The next look, unless one is due sooner.
    private func scheduleLook(after seconds: TimeInterval) {
        guard comms.config.enabled, !looking else { return }
        let due = Date().addingTimeInterval(seconds)
        if let next = nextLookDue, next <= due, nextLook != nil { return }
        nextLook?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.nextLook = nil
                self?.lookAtSpeechServer()
            }
        }
        nextLook = work
        nextLookDue = due
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Stops any active COMMS or debrief voice output when another speaker starts.
    func yieldVoices() {
        comms.yieldVoice()
        debrief.yield()
    }

    /// Restores any ducked media synchronously when the app terminates mid-turn.
    func restoreMediaSync() {
        audioFocusSources.removeAll()
        onDuckVideo?(false, app.cfg.dax.duckVolume)
        if case .restoreVolume(let original, let expected) = spotifyDuck.restore() {
            SpotifyClient.restoreVolumeSync(to: original, expectedDucked: expected)
        }
    }

    /// Ref-counts audio focus across COMMS, debrief, and weather bulletin speech so ducking stays
    /// active across handoffs without restoring prematurely.
    func setAudioFocus(_ on: Bool, source: String) {
        let wasActive = !audioFocusSources.isEmpty
        if on { audioFocusSources.insert(source) } else { audioFocusSources.remove(source) }
        let isActive = !audioFocusSources.isEmpty
        if !wasActive && isActive {
            audioFocus(true)
        } else if wasActive && !isActive {
            audioFocus(false)
        }
    }

    /// Active media (Spotify or Plex) lowers in volume while you talk and she answers, and comes back up after.
    private func audioFocus(_ on: Bool) {
        if on {
            guard app.cfg.dax.duckMedia else { return }
            let factor = app.cfg.dax.duckVolume
            onDuckVideo?(true, factor)
            guard app.spotifyRunning else { return }
            if case .readVolume(let token) = spotifyDuck.duck(factor: factor, spotifyPlaying: app.spotify?.state == .playing) {
                Task { [weak self] in
                    guard let self else { return }
                    switch await SpotifyClient.readVolume() {
                    case .success(let volume):
                        self.app.spotifyError = nil
                        if case .setVolume(let target) = self.spotifyDuck.didReadVolume(volume, token: token) {
                            if case .failure(let e) = await SpotifyClient.setVolume(target) {
                                self.app.spotifyError = e
                            }
                        }
                    case .failure(let e):
                        self.app.spotifyError = e
                        _ = self.spotifyDuck.didReadVolume(nil, token: token)
                    }
                }
            }
        } else {
            onDuckVideo?(false, app.cfg.dax.duckVolume)
            if case .restoreVolume(let original, let expected) = spotifyDuck.restore() {
                Task { [weak self] in
                    if case .failure(let e) = await SpotifyClient.restoreVolume(to: original, expectedDucked: expected) {
                        self?.app.spotifyError = e
                    }
                }
            }
        }
    }
}
