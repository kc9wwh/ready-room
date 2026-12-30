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
    private let debriefPanelState = CommsSidePanelState()
    private var debriefWindow: CommsSidePanelWindow?
    private let daxPanelState = CommsSidePanelState()
    private var daxPanelWindow: CommsSidePanelWindow?
    private var daxHover: DaxPanelHoverController?
    private var daxPairFloats = false
    /// The one TUI pane: every shell tab lives in this flyout, sharing its window and pin.
    private var terminalFlyout: TerminalFlyoutWindow?
    /// The pane's state, mirrored onto the QUICK pill.
    private var terminalSessions = QuickTerminalSessions()
    /// The editor "Open Config…" types into the TUI, resolved once per launch.
    private var configEditorPath: String?
    private var configEditorTried = false
    /// The Slack pane's state watch (pill, boot surface, TUI clamp).
    private var slackWatch: AnyCancellable?
    /// Slack's unread counts watch, updating only the pill's unread state (never dock layout).
    private var slackUnreadWatch: AnyCancellable?
    /// The Messages (TXT) pane, in the Slack pane's slot: its state watch mirrors the pill and the TUI clamp.
    let messages = MessagesModel()
    private var messagesWatch: AnyCancellable?
    /// Messages' unread state watch, updating only the pill's unread state (never dock layout).
    private var messagesUnreadWatch: AnyCancellable?
    /// T3 Code's running and database state, for the T3 CODE QUICK pill.
    private var t3CodeMonitor: T3CodeStatusMonitor?
    /// The default browser's running state, for the WEB QUICK pill.
    private let browserMonitor = BrowserStatusMonitor()
    /// User-configured apps' running states, for their QUICK pills.
    private let quickAppMonitor = QuickAppStatusMonitor()
    private var quickAppsWatch: AnyCancellable?
    /// Re-places open QUICK panes when the QUICK row shifts vertically.
    private var tuiAnchorWatch: AnyCancellable?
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
        t3CodeMonitor?.stop()
        browserMonitor.stop()
        quickAppMonitor.stop()
        specs.shutdown()
        app.slack.shutdown()
        messages.shutdown()
        closeTerminals()
        closeMissionLogs()
        missions.shutdown()
        missionServer.stop()
        daxHover?.shutdown()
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
        let t3Monitor = T3CodeStatusMonitor()
        t3Monitor.onChange = { [weak self] state in self?.sidePanelState.quickT3Code = state }
        self.t3CodeMonitor = t3Monitor
        t3Monitor.start()
        // The WEB pill lights while the default browser is up; FILES is always lit (Finder always runs).
        browserMonitor.onChange = { [weak self] running in self?.sidePanelState.quickWebRunning = running }
        browserMonitor.start()
        quickAppMonitor.onChange = { [weak self] running in self?.sidePanelState.quickAppRunning = running }
        quickAppMonitor.start(apps: app.cfg.quickApps)
        let sidePanel = CommsSidePanelWindow(
            state: sidePanelState,
            content: CommsSidePanelRoot(model: app, comms: comms, state: sidePanelState, viz: viz,
                                        missions: missions, debrief: debrief, specs: specs, daxPanel: daxPanel, layer: .content,
                                        onQuickTerminal: { [weak self] in self?.openTerminal() },
                                        onSlackDock: { [weak self] in self?.openSlack() },
                                        onTxtDock: { [weak self] in self?.openTxt() },
                                        onT3Code: { [weak self] in self?.openT3Code() },
                                        onWeb: { [weak self] in self?.openWeb() },
                                        onFiles: { [weak self] in self?.openFiles() },
                                        onQuickApp: { [weak self] bundleID in self?.openQuickApp(bundleID: bundleID) },
                                        onMissionLogs: { [weak self] in self?.openMissionLogs() },
                                        onOpenMissionLog: { [weak self] path in self?.openMissionLog(path) }),
            glass: CommsSidePanelRoot(model: app, comms: comms, state: sidePanelState, viz: viz,
                                      missions: missions, debrief: debrief, specs: specs, daxPanel: daxPanel, layer: .underlay,
                                      onQuickTerminal: { [weak self] in self?.openTerminal() },
                                      onSlackDock: { [weak self] in self?.openSlack() },
                                      onTxtDock: { [weak self] in self?.openTxt() },
                                      onT3Code: { [weak self] in self?.openT3Code() },
                                      onWeb: { [weak self] in self?.openWeb() },
                                      onFiles: { [weak self] in self?.openFiles() },
                                      onQuickApp: { [weak self] bundleID in self?.openQuickApp(bundleID: bundleID) },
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
                let panel = self?.sidePanelFrame(screen: screen, visible: visible, scale: scale)
                    ?? CommsSidePanelMetrics.frame(in: visible, scale: scale)
                return DebriefMetrics.frame(panel: panel, visible: visible, scale: scale)
            }
        )
        debriefWindow.growPhases = true
        debriefWindow.onCancel = { [weak debrief] in debrief?.close() }
        debriefWindow.onHidden = { [weak debrief] in debrief?.didHide() }
        self.debriefWindow = debriefWindow
        let daxHover = DaxPanelHoverController(model: app)
        let daxPanelWindow = CommsSidePanelWindow(
            state: daxPanelState,
            content: daxPanelRoot(.content, hover: daxHover),
            glass: daxPanelRoot(.underlay, hover: nil),
            width: DaxPanelMetrics.windowWidth,
            frame: { [weak self] screen, visible, scale in
                let panel = self?.sidePanelFrame(screen: screen, visible: visible, scale: scale)
                    ?? CommsSidePanelMetrics.frame(in: visible, scale: scale)
                let desired = self?.daxPanelDesiredWidth() ?? DaxPanelMetrics.width
                return DaxPanelMetrics.frame(panel: panel, visible: visible, scale: scale, panelWidth: desired)
            }
        )
        daxPanelWindow.growPhases = true
        daxPanelWindow.onCancel = { [weak daxPanel] in daxPanel?.close() }
        daxHover.attach(to: daxPanelWindow.panel)
        daxHover.canShow = { [weak self] in
            guard let self else { return false }
            return self.sidePanelShown && self.daxPanel.isOpen && self.daxPanelState.revealed
        }
        self.daxPanelWindow = daxPanelWindow
        self.daxHover = daxHover
        // Opening the ops panel clears the other surfaces that share the left slot; a new approval counts as opening.
        daxPanel.onOpened = { [weak self] in
            self?.debrief.close()
            self?.minimizeTerminals()
            self?.closeMissionLogs()
            self?.closeDockPanes()
        }
        // The shared R2 pop-out exists once the controller and its host screen do.
        app.slack.prepareDock(model: app)
        app.slack.onDockFocusChange = { [weak self] _ in self?.applyFloat() }
        // The dock closing (its CLOSE pill, a tab switch) re-syncs its pill and frees the TUI's floor.
        app.slack.onDockClose = { [weak self] in
            self?.syncQuickSlack()
            self?.relayoutTerminal()
        }
        messages.prepareDock(model: app)
        messages.onDockFocusChange = { [weak self] _ in self?.applyFloat() }
        // The TXT pane closing frees the TUI's floor and re-syncs its pill, like the Slack dock's.
        messages.onDockClose = { [weak self] in
            self?.syncQuickTxt()
            self?.relayoutTerminal()
        }
        // New panel content is filed under the exchange in flight, for its LOG pill.
        daxPanel.messageID = { [weak comms] in comms?.currentExchange }
        // A QUICK pane that's out keeps its place: the ops panel stays closed and the LOG pill opens it.
        daxPanel.canAutoOpen = { [weak self] in
            guard let self else { return true }
            return CommsSidePanelFloat.opsPanelMayAutoOpen(slackOpen: self.app.slack.dockOpen,
                                                           txtOpen: self.messages.dockOpen,
                                                           tuiOpen: self.terminalFlyout?.isOpen ?? false)
        }
        // ALWAYS ALLOW on a mission card or its debrief: save the rule once the question is approved.
        missions.onAlwaysAllow = { [weak self] request in self?.saveAllow(request) }
        // The row's only move hook: the flyout follows the row, and the side panel the column's screen and scale.
        slot.onMove = { [weak self] in
            guard let self else { return }
            self.flyoutWindow?.relayout()
            self.syncSurfaces(open: self.comms.isOpen)
            self.relayoutTerminal()
            self.relayoutMissionLogs()
            self.relayoutSlack()
            self.relayoutMessages()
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
                self.syncSurfaces(open: self.comms.isOpen)
                self.relayoutTerminal()
                self.relayoutMissionLogs()
                self.relayoutSlack()
                self.relayoutMessages()
            }
        }
        quickAppsWatch = app.$cfg.map(\.quickApps).removeDuplicates().sink { [weak self] apps in
            DispatchQueue.main.async { self?.quickAppMonitor.start(apps: apps) }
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
        // The dock pill and the TUI clamp follow the Slack page's own state. Booting fronts the dock
        // as the boot surface: a hidden Slack page stalls at its shell, and the titled probe window
        // was a black void in the corner — the dock at its real frame is the honest surface. Slack's
        // Split view flips the dock's width, so the open pane is re-placed on that change too.
        slackWatch = Publishers.MergeMany([
            app.slack.$dockOpen.removeDuplicates().map { _ in () },
            app.slack.$enabled.removeDuplicates().map { _ in () },
            app.slack.$loaded.removeDuplicates().map { _ in () },
            app.slack.$booting.removeDuplicates().map { _ in () },
            app.slack.$splitView.removeDuplicates().map { _ in () },
        ]).sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.syncQuickSlack()
                self.relayoutSlack()
                self.relayoutTerminal()
                if self.app.slack.booting, !self.app.slack.dockOpen { self.openSlackBootDock() }
            }
        }
        slackUnreadWatch = Publishers.Merge3(
            app.slack.$unread.removeDuplicates().map { _ in () },
            app.slack.$mentions.removeDuplicates().map { _ in () },
            app.slack.$needsSignIn.removeDuplicates().map { _ in () }
        ).sink { [weak self] in
            DispatchQueue.main.async { self?.syncQuickSlack() }
        }
        tuiAnchorWatch = sidePanelState.$tuiAnchorY.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.relayoutSlack()
                self.relayoutMessages()
                self.relayoutTerminal()
            }
        }
        // The TXT pill and the TUI clamp follow the Messages pane's state, like the Slack dock's.
        messagesWatch = Publishers.MergeMany([
            messages.$dockOpen.removeDuplicates().map { _ in () },
            messages.$loaded.removeDuplicates().map { _ in () },
        ]).sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.syncQuickTxt()
                self.relayoutTerminal()
            }
        }
        messagesUnreadWatch = messages.$hasUnread.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncQuickTxt() }
        }
        if app.slack.booting, !app.slack.dockOpen { openSlackBootDock() }
        daxOpenWatch = Publishers.Merge3(
            daxPanel.$isOpen.removeDuplicates().map { _ in () },
            daxPanel.$payload.removeDuplicates().map { _ in () },
            daxPanel.$pendingApprovals.removeDuplicates().map { _ in () }
        ).sink { [weak self] in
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

    func place() { slot.place() }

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
        guard terminalSessions.status != .open else {
            // Showing already: this tap shrinks the panel back into the sidebar; every tab keeps running.
            debrief.close()
            daxPanel.close()
            terminalFlyout?.minimize()
            terminalSessions.minimized()
            syncQuickTerminals()
            return
        }
        revealTerminal()
        syncQuickTerminals()
    }

    /// The pane showing, started or restored; a showing pane stays showing. With a `command`, a tab
    /// runs it: a fresh pane spends its first tab on it, a showing one gets another, and a full rail
    /// types into the active tab.
    private func revealTerminal(command: String? = nil) {
        debrief.close()
        daxPanel.close()
        guard let screen = columnScreen,
              let tuiCenter = sidePanelState.tuiAnchorY else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let screenY = panel.maxY - tuiCenter * scale
        // The pane is gone only when its last tab ended; never restore a dead one.
        if terminalFlyout == nil { terminalSessions.ended() }
        let fresh = terminalSessions.status == .idle
        if terminalSessions.status == .open {
            // Showing already: bring it back to front; its tabs keep running.
            terminalFlyout?.focus()
        } else {
            switch terminalSessions.tap() {
            case .minimize:
                // Unreachable: tap() only minimizes a showing pane.
                break
            case .restore:
                terminalFlyout?.open(commsPanel: panel, tuiAnchorY: screenY, on: screen,
                                     bottomLimit: dockPaneBottomLimit(screen: screen, scale: scale),
                                     stackedWithDock: dockPaneOpen)
            case .start:
                let flyout = makeTerminalFlyout()
                terminalFlyout = flyout
                flyout.open(commsPanel: panel, tuiAnchorY: screenY, on: screen,
                            bottomLimit: dockPaneBottomLimit(screen: screen, scale: scale),
                            stackedWithDock: dockPaneOpen)
            }
        }
        if let command, let tabs = terminalFlyout?.tabs {
            // A fresh pane already opened its first tab; a showing one gets another for the command.
            if !fresh, TerminalRail.canOpen(count: tabs.tabs.count) { tabs.openTab() }
            tabs.run(command)
        }
    }

    /// "Open Config…" from the menu bar: config.json opens in the built-in TUI, in the first installed
    /// editor — nvim, then vim, then nano — in its own tab. With no editor installed, the old TextEdit
    /// open stays as the fallback.
    func openConfigInTerminal() {
        guard let editor = configEditor() else {
            openConfigInTextEdit()
            return
        }
        revealTerminal(command: ConfigEditor.command(editor: editor, file: AppConfig.url.path))
    }

    /// The fallback for a Mac with no editor installed: config.json in TextEdit, as before.
    private func openConfigInTextEdit() {
        let url = AppConfig.url
        if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// The editor for "Open Config…": the first of nvim, vim, nano a login shell finds. Resolved once
    /// per launch; nil when none is installed.
    private func configEditor() -> String? {
        if configEditorTried { return configEditorPath }
        configEditorTried = true
        configEditorPath = ConfigEditor.firstPath(in: ConfigEditor.loginShellLookup())
        return configEditorPath
    }

    /// The QUICK CODE pill: minimizes T3 Code when it's in front, otherwise opens or fronts it.
    private func openT3Code() {
        t3CodeMonitor?.acknowledge()
        QuickLaunch.openT3Code()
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

    // MARK: Dock panes (Slack and Messages, stacked under the TUI)

    /// The column's right edge in screen coordinates, for clamping pop-outs clear of it.
    private func columnMaxX(_ screen: NSScreen, scale: CGFloat) -> CGFloat {
        screen.frame.minX + CGFloat(app.cfg.left) + CGFloat(app.cfg.width) * scale
    }

    /// The QUICK row's screen-space midpoint, shared by both dock panes' connector bars.
    private func dockAnchorY(panel: CGRect, scale: CGFloat) -> CGFloat {
        sidePanelState.tuiAnchorY.map { panel.maxY - $0 * scale } ?? panel.midY
    }

    /// Whether a dock pane is out: Slack and Messages share the screen-bottom slot, so at most one is.
    private var dockPaneOpen: Bool { app.slack.dockOpen || messages.dockOpen }

    /// Boot surface: the dock, auto-opened, closing itself at the terminal state unless claimed.
    /// It shares the Messages pane's slot, so a boot puts an open TXT pane away first.
    private func openSlackBootDock() {
        guard let screen = columnScreen, app.slack.enabled, !app.slack.dockOpen else { return }
        closeTxtDock()
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let frame = SlackDockGeometry.dockFrame(panel: panel, visible: screen.visibleFrame, scale: scale,
                                                columnMaxX: columnMaxX(screen, scale: scale),
                                                width: SlackDockMetrics.width(splitView: app.slack.splitView))
        app.slack.openDockForBoot(frame: frame, anchorY: dockAnchorY(panel: panel, scale: scale),
                                  commsPanel: panel, on: screen)
        syncQuickSlack()
    }

    /// The SLACK pill (or SIGN IN): toggles the Slack pane on the screen bottom, stacked under the
    /// TUI when both are open — opening it does not shrink the TUI away, only bounds it below.
    /// A tap during auto-boot claims the pane instead of toggling it shut back into the stall.
    /// The Messages pane shares the slot: opening Slack puts it away.
    private func openSlack() {
        debrief.close()
        daxPanel.close()
        closeMissionLogs()
        guard app.slack.enabled else { return }
        if app.slack.bootDockAuto {
            app.slack.markDockUserOpened()
            syncQuickSlack()
            return
        }
        if app.slack.dockOpen {
            app.slack.closeDock()
            return
        }
        closeTxtDock()
        guard let screen = columnScreen else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let frame = SlackDockGeometry.dockFrame(panel: panel, visible: screen.visibleFrame, scale: scale,
                                                columnMaxX: columnMaxX(screen, scale: scale),
                                                width: SlackDockMetrics.width(splitView: app.slack.splitView))
        app.slack.openDock(frame: frame, anchorY: dockAnchorY(panel: panel, scale: scale),
                           commsPanel: panel, on: screen)
        syncQuickSlack()
        relayoutTerminal()
    }

    /// The pane closes: its page returns to the hidden probe and keeps loading there.
    private func closeSlackDock() {
        guard app.slack.dockOpen else { return }
        app.slack.closeDock()
    }

    /// Mirrors the pane's state onto the SLACK pill: open, loaded minimized, or never opened.
    private func syncQuickSlack() {
        sidePanelState.quickSlack = app.slack.dockOpen ? .open : app.slack.loaded ? .minimized : .idle
        sidePanelState.quickSlackUnread = CommsSidePanelChrome.slackHasUnread(
            enabled: app.slack.enabled, needsSignIn: app.slack.needsSignIn,
            unread: app.slack.unread, mentions: app.slack.mentions)
    }

    /// The QUICK TXT pill: toggles the Google Messages pane in the Slack pane's slot — the two share
    /// it, so opening one puts the other away — stacked under the TUI when both are open. The page is
    /// made on the first open and lives on in its window, so reopening never reloads it.
    private func openTxt() {
        debrief.close()
        daxPanel.close()
        closeMissionLogs()
        closeSlackDock()
        if messages.dockOpen {
            messages.closeDock()
            return
        }
        guard let screen = columnScreen else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let frame = SlackDockGeometry.dockFrame(panel: panel, visible: screen.visibleFrame, scale: scale,
                                                columnMaxX: columnMaxX(screen, scale: scale),
                                                width: MessagesDockMetrics.desiredWidth)
        messages.openDock(frame: frame, anchorY: dockAnchorY(panel: panel, scale: scale),
                          commsPanel: panel, on: screen)
        syncQuickTxt()
        relayoutTerminal()
    }

    /// The Messages pane closes: its page stays hosted in its window, ready for the next open.
    private func closeTxtDock() {
        guard messages.dockOpen else { return }
        messages.closeDock()
    }

    /// Mirrors the pane's state onto the TXT pill: open, loaded minimized, or never opened.
    private func syncQuickTxt() {
        sidePanelState.quickTxt = messages.dockOpen ? .open : messages.loaded ? .minimized : .idle
        sidePanelState.quickTxtUnread = messages.hasUnread
    }

    /// Whatever takes the left slot puts both dock panes away.
    private func closeDockPanes() {
        closeSlackDock()
        closeTxtDock()
    }

    /// The screen-coordinate floor the TUI pane may not cross while a dock pane is out below it:
    /// the pane's top plus the stack gap. Zero when no pane is out (the TUI keeps its full height).
    private func dockPaneBottomLimit(screen: NSScreen, scale: CGFloat) -> CGFloat {
        guard dockPaneOpen else { return 0 }
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let pane = SlackDockGeometry.dockFrame(panel: panel, visible: screen.visibleFrame, scale: scale,
                                               columnMaxX: columnMaxX(screen, scale: scale))
        return pane.maxY + SlackDockMetrics.gap * scale
    }

    /// Follows screen, scale and panel moves, like the terminal pane. Also the Split view width change:
    /// the Slack dock grows 30% while Slack's own Split view is open and shrinks back when it closes.
    private func relayoutSlack() {
        guard app.slack.dockOpen, let screen = columnScreen else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let frame = SlackDockGeometry.dockFrame(panel: panel, visible: screen.visibleFrame, scale: scale,
                                                columnMaxX: columnMaxX(screen, scale: scale),
                                                width: SlackDockMetrics.width(splitView: app.slack.splitView))
        app.slack.placeDock(frame: frame, anchorY: dockAnchorY(panel: panel, scale: scale),
                            commsPanel: panel, on: screen)
    }

    /// Follows screen, scale and panel moves for the Messages pane, like the Slack one.
    private func relayoutMessages() {
        guard messages.dockOpen, let screen = columnScreen else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let frame = SlackDockGeometry.dockFrame(panel: panel, visible: screen.visibleFrame, scale: scale,
                                                columnMaxX: columnMaxX(screen, scale: scale),
                                                width: MessagesDockMetrics.desiredWidth)
        messages.placeDock(frame: frame, anchorY: dockAnchorY(panel: panel, scale: scale),
                           commsPanel: panel, on: screen)
    }

    private func relayoutTerminal() {
        guard let screen = columnScreen,
              let tuiCenter = sidePanelState.tuiAnchorY,
              let terminalFlyout, terminalFlyout.isOpen else { return }
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let screenY = panel.maxY - tuiCenter * scale
        terminalFlyout.relayout(commsPanel: panel, tuiAnchorY: screenY, on: screen,
                                bottomLimit: dockPaneBottomLimit(screen: screen, scale: scale),
                                stackedWithDock: dockPaneOpen)
    }

    // MARK: QUICK launchers

    /// The QUICK WEB pill: the system's default browser, minimized when in front, otherwise fronted or launched.
    private func openWeb() { QuickLaunch.openDefaultBrowser() }

    /// The QUICK FILES pill: Finder, minimized when in front, otherwise fronted or a home-folder window.
    private func openFiles() { QuickLaunch.openFiles() }

    /// A configured QUICK app: the shared launch/front/restore/minimize toggle, with running-only coloring.
    private func openQuickApp(bundleID: String) {
        guard app.cfg.quickApps.contains(where: { $0.bundleID == bundleID }) else { return }
        QuickLaunch.openApp(bundleID: bundleID)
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
        let scale = CGFloat(app.cfg.scale)
        let panel = sidePanelFrame(screen: screen.frame, visible: screen.visibleFrame, scale: scale)
        let anchor = sidePanelState.missionLogsAnchorY.map { panel.maxY - $0 * scale } ?? panel.midY
        if missionLogsFlyout == nil {
            missionLogsFlyout = MissionLogsFlyoutWindow(model: app, root: missions.missionsRoot)
        }
        guard let flyout = missionLogsFlyout else { return nil }
        debrief.close()
        daxPanel.close()
        closeDockPanes()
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
    private func daxPanelRoot(_ layer: GlassLayer, hover: DaxPanelHoverController? = nil) -> DaxPanelRoot {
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
            layer: layer, hover: hover
        )
    }

    /// The ops panel's auto-width for the current payload and mission titles.
    private func daxPanelDesiredWidth() -> CGFloat {
        var titles: [String: String] = [:]
        for mission in missions.missions { titles[mission.id] = mission.title }
        let cfg = app.cfg
        return DaxPanelSizing.panelWidth(payload: daxPanel.payload, missionTitles: titles,
                                         railWidth: CGFloat(cfg.railWidth),
                                         backdropInset: PanelBackdrop.inset(cfg),
                                         measure: DaxPanelTextMeasure.measure)
    }

    /// The hover card aligns with the ops panel's content column; keep its screen geometry current.
    private func updateDaxHoverLayout() {
        guard let hover = daxHover, let panel = daxPanelWindow?.panel else { return }
        let scale = CGFloat(app.cfg.scale)
        let content = DaxHoverCardGeometry.panelContentColumn(
            windowFrame: panel.frame, railWidth: CGFloat(app.cfg.railWidth),
            backdropInset: PanelBackdrop.inset(app.cfg), scale: scale)
        hover.updateLayout(panelContent: content, scale: scale)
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
            refloat(state: floatState)
            // Never takes the keyboard, so the hotkey doesn't pull focus from the app you're typing in. Called on
            // every move, config change and isOpen publish; a repeat at the same place and scale does nothing.
            sidePanel.show(on: screen, scale: CGFloat(app.cfg.scale))
        } else {
            sidePanelShown = false
            refloat(state: floatState)
            sidePanel.hide()
            debrief.close()
            daxPanel.close()
            minimizeTerminals()
            closeMissionLogs()
            closeDockPanes()
        }
        t3CodeMonitor?.setActive(sidePanelShown)
        syncDebrief(openID: debrief.openID)
        syncDaxPanel()
        updateViz()
    }

    private func syncDebrief(openID: String?) {
        guard let debriefWindow else { return }
        if openID != nil {
            minimizeTerminals()
            closeMissionLogs()
            daxPanel.close()
            closeDockPanes()
        }
        let shown = sidePanelShown && openID != nil
        refloatDebrief(open: shown, state: debriefFloatState)
        if shown, let screen = columnScreen {
            debriefWindow.show(on: screen, scale: CGFloat(app.cfg.scale))
        } else {
            debriefWindow.hide()
        }
        updateViz()
    }

    /// Shows or hides the ops sub-panel with its model's open state, beside the side panel.
    private func syncDaxPanel() {
        guard let daxPanelWindow else { return }
        daxHover?.dismiss()
        let shown = sidePanelShown && daxPanel.isOpen
        if shown, let screen = columnScreen {
            daxPanelWindow.show(on: screen, scale: CGFloat(app.cfg.scale))
            updateDaxHoverLayout()
        } else {
            daxPanelWindow.hide()
        }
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
            || terminalFloat.focused || app.slack.dockFocused || messages.dockFocused
        let pairFloats = CommsSidePanelFloat.pairFloats(sideFloats: sideFloats, debriefFloats: debriefFloats,
                                                        opsFloats: opsFloats, focusFloats: focusFloats,
                                                        terminalPinned: terminalFloat.pinned)
        sidePanel?.floatsUnfocused = pairFloats
        debriefWindow?.floatsUnfocused = pairFloats
        daxPanelWindow?.floatsUnfocused = pairFloats
        // Dropping back to the desktop while unfocused must not leave a hover card floating over the app in front.
        if daxPairFloats && !pairFloats { daxHover?.dismiss() }
        daxPairFloats = pairFloats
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
