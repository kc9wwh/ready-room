import AppKit
import Combine
import EventKit
import SwiftUI

/// Everything the panel shows, refreshed on its own schedule:
/// clock every 15 s · calendar every 60 s and on any change · station 60 s · forecast 15 min · alerts 5 min ·
/// Claude every `claude.refreshMinutes` (10 by default), backing off when the usage endpoint answers 429.
@MainActor
final class Model: ObservableObject {
    @Published var now = Date()
    @Published var cfg = AppConfig.load() {
        didSet {
            if cfg.media != oldValue.media { animateMedia(to: cfg.media) }
            if started, cfg.slack != oldValue.slack {
                slack.start(enabled: cfg.slack.enabled, zoom: cfg.slack.zoom)
            }
            if cfg.claudeSource != oldValue.claudeSource {
                claudeGeneration += 1
                claudeInFlight = false
                claudePaused = false
                claudeBackoff = 0
                claudeNextAttempt = .distantPast
                usageError = nil
            }
        }
    }
    /// 0 = AUDIO, 1 = VIDEO; animated when `cfg.media` changes so the section grows and shrinks smoothly.
    @Published var mediaExpansion: Double = 0
    @Published var station: StationReading?
    @Published var forecast: Forecast?
    @Published var alerts: [WxAlert] = []
    @Published var usage: ClaudeUsage? = ClaudeUsageClient.loadCached()
    @Published var usageError: ClaudeLinkError?
    @Published var events: [AgendaEvent] = []
    @Published var antigravity: AntigravityUsage? = AntigravityClient.loadCached()
    @Published var antigravityError: AntigravityError?
    @Published var calendarStatus: EKAuthorizationStatus = .notDetermined
    @Published var spotify: SpotifyTrack?
    @Published var spotifyError: SpotifyError?
    @Published var spotifyRunning = SpotifyClient.isRunning
    /// Where the ATMOS section drew an active weather alert line, in unscaled panel points (top-left origin).
    @Published var atmosAlertFrame: CGRect?
    /// Where the panel left room for the audio buttons, in unscaled panel points (top-left origin).
    @Published var audioControlsFrame: CGRect?
    /// Where the panel left room for the TASKS rows, in unscaled panel points (top-left origin).
    @Published var todoSlotFrame: CGRect?
    /// Where the panel left room for the COMMS row, in unscaled panel points (top-left origin).
    @Published var commsSlotFrame: CGRect?
    /// Where the MEDIA rail drew its AUDIO / VIDEO tabs, in unscaled panel points (top-left origin).
    @Published var mediaTabsFrame: CGRect?
    /// Where the MEDIA section left room for the video, in unscaled panel points (top-left origin).
    @Published var videoSlotFrame: CGRect?
    /// Whether the On Deck library flyout is open (lights up the DECK rail tab).
    @Published var deckOpen = false

    let calendar = CalendarSource()
    /// The AUDIO section's spectrum analyzer; runs only while Spotify is playing.
    let spectrum = SpectrumMonitor()
    private var spectrumWatch: AnyCancellable?
    /// Tasks from ~/.config/ready-room/tasks.json.
    let todos: TodoStore
    /// The Slack readout's hidden probe page; started by start(), never loaded for renders.
    let slack = SlackModel()
    private var todosWatch: AnyCancellable?
    var onLayoutChange: (() -> Void)?

    private var lastRun: [String: Date] = [:]
    private var configStamp: Date? = AppConfig.modificationDate()
    private var timer: Timer?
    private var started = false
    private var mediaTimer: Timer?
    private var mediaFrom: Double = 0
    private var mediaTo: Double = 0
    private var mediaStart = Date()
    private var antigravityInFlight = false
    private var claudePaused = false
    private var claudeInFlight = false
    private var claudeGeneration = 0
    /// When the next usage request may go out, and how long the current 429 backoff is.
    @Published private(set) var claudeNextAttempt = Date.distantPast
    /// When Claude Code's token expires, from the last Keychain read.
    @Published private(set) var claudeTokenExpiry: Date?
    /// Stored claude.ai session metadata when `claude.source == "web"`.
    @Published private(set) var claudeAuth: ClaudeAuth = ClaudeAuthStore.load()
    @Published private(set) var claudeOrganizations: [ClaudeOrganization] = []
    private var claudeBackoff: TimeInterval = 0

    var theme: Theme { Theme(name: cfg.theme, overrides: cfg.colors) }

    /// `todoFile` is only swapped for offline renders (tools/promo), so they never touch your real tasks.
    init(todoFile: TodoFile = .standard) {
        todos = TodoStore(file: todoFile)
        mediaExpansion = cfg.media == .video ? 1 : 0
    }

    func start() {
        started = true
        slack.start(enabled: cfg.slack.enabled, zoom: cfg.slack.zoom)
        // The panel shows the store's warning line, so redraw when the store changes.
        todosWatch = todos.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        calendarStatus = calendar.status
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reloadEvents() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if calendar.status == .notDetermined {
            Task {
                _ = await calendar.requestAccess()
                calendarStatus = calendar.status
                reloadEvents()
            }
        }
        observeSpotify()
        // @Published hands over the new values before storing them, so use those rather than self's.
        spectrumWatch = Publishers.CombineLatest3($spotify, $spotifyRunning, $cfg).sink { [weak self] track, running, cfg in
            self?.spectrum.setActive(cfg.spotifyEnabled && cfg.spotifyAnalyzer && cfg.media == .audio && running && track?.state == .playing)
        }
        tick(force: true)
    }

    // MARK: Spotify

    /// Track changes come from Spotify's own notification; launch and quit from NSWorkspace.
    /// Both are cheap, so they're always on and `spotify.enabled` only decides what's shown.
    private func observeSpotify() {
        DistributedNotificationCenter.default().addObserver(forName: SpotifyClient.changed, object: nil, queue: .main) { [weak self] note in
            let track = note.userInfo.flatMap { SpotifyTrack(notification: $0) }
            Task { @MainActor in
                self?.spotifyRunning = true
                self?.spotify = track
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == SpotifyClient.bundleID else { return }
                let launched = name == NSWorkspace.didLaunchApplicationNotification
                Task { @MainActor in
                    self?.spotifyRunning = launched
                    if !launched { self?.spotify = nil }
                }
            }
        }
        refreshSpotify()
    }

    /// Asks Spotify for its state once, for when it was already playing before Ready Room started.
    func refreshSpotify() {
        spotifyRunning = SpotifyClient.isRunning
        guard cfg.spotifyEnabled, spotifyRunning else { return }
        Task {
            switch await SpotifyClient.read() {
            case .success(let t):
                spotify = t
                spotifyError = nil
            case .failure(let e):
                spotifyError = e
            }
        }
    }

    /// Switches MEDIA now, then writes config.json (the file watch reloads the same value).
    func setMedia(_ mode: MediaMode) {
        guard cfg.media != mode else { return }
        var c = cfg
        c.media = mode
        cfg = c
        AppConfig.setMedia(mode)
    }

    private func animateMedia(to mode: MediaMode) {
        let target = mode == .video ? 1.0 : 0.0
        mediaTimer?.invalidate()
        mediaTimer = nil
        guard started else {
            mediaExpansion = target
            return
        }
        mediaFrom = mediaExpansion
        mediaTo = target
        mediaStart = Date()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                let step = MediaTransition.progress(from: self.mediaFrom, to: self.mediaTo,
                                                    elapsed: Date().timeIntervalSince(self.mediaStart))
                self.mediaExpansion = step.value
                if step.done {
                    timer.invalidate()
                    self.mediaTimer = nil
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        mediaTimer = t
    }

    func spotifyCommand(_ command: SpotifyCommand) {
        Task {
            switch await SpotifyClient.send(command) {
            case .success:
                spotifyError = nil
            case .failure(let e):
                spotifyError = e
            }
        }
    }

    private func due(_ key: String, every: TimeInterval, force: Bool) -> Bool {
        if !force, let last = lastRun[key], now.timeIntervalSince(last) < every { return false }
        lastRun[key] = now
        return true
    }

    func refreshAll() {
        claudeGeneration += 1
        claudeInFlight = false
        claudePaused = false
        claudeNextAttempt = .distantPast
        claudeBackoff = 0
        cfg = AppConfig.load()
        claudeAuth = ClaudeAuthStore.load()
        refreshSpotify()
        tick(force: true)
    }

    func setClaudeSource(_ source: ClaudeSource) {
        guard cfg.claudeSource != source else { return }
        var c = cfg
        c.claudeSource = source
        cfg = c
        AppConfig.setClaudeSource(source)
        tick(force: true)
    }

    func completeClaudeWebSignIn(sessionKey: String, expiresAt: Date?, cookies: [HTTPCookie]) async -> ClaudeLinkError? {
        switch await ClaudeUsageClient.fetchOrganizationsWithRetry(sessionKey: sessionKey, cookies: cookies) {
        case .failure(let err):
            return err
        case .success(let (orgs, renewed)):
            guard let preferred = ClaudeOrganization.preferred(from: orgs, current: claudeAuth.organizationId) else {
                return .noOrganization
            }
            let auth = ClaudeAuth(
                sessionKey: renewed?.0 ?? sessionKey,
                expiresAt: renewed?.1 ?? expiresAt,
                organizationId: preferred.uuid,
                organizationName: preferred.name,
                signedOut: false
            )
            ClaudeAuthStore.save(auth)
            claudeAuth = auth
            claudeOrganizations = orgs
            claudeGeneration += 1
            claudeInFlight = false
            claudePaused = false
            claudeBackoff = 0
            claudeNextAttempt = .distantPast
            usageError = nil
            tick(force: true)
            return nil
        }
    }

    func selectClaudeOrganization(_ orgID: String) {
        var auth = claudeAuth
        auth.organizationId = orgID
        if let match = claudeOrganizations.first(where: { $0.uuid == orgID }) {
            auth.organizationName = match.name
        }
        ClaudeAuthStore.save(auth)
        claudeAuth = auth
        claudeGeneration += 1
        claudeInFlight = false
        claudePaused = false
        claudeBackoff = 0
        claudeNextAttempt = .distantPast
        tick(force: true)
    }

    func refreshClaudeAfterClearance() {
        claudeGeneration += 1
        claudeInFlight = false
        claudePaused = false
        claudeBackoff = 0
        claudeNextAttempt = .distantPast
        tick(force: true)
    }

    func signOutClaude() {
        ClaudeAuthStore.clear()
        claudeAuth = ClaudeAuthStore.load()
        claudeOrganizations = []
        claudeGeneration += 1
        claudeInFlight = false
        usageError = .notSignedIn
        claudePaused = true
    }

    func tick(force: Bool = false) {
        now = Date()

        let stamp = AppConfig.modificationDate()
        if stamp != configStamp {
            configStamp = stamp
            cfg = AppConfig.load()
            onLayoutChange?()
            lastRun.removeAll()
            if spotify == nil { refreshSpotify() }
        }
        let f = force || lastRun.isEmpty
        todos.reloadIfChanged()

        if due("calendar", every: 60, force: f) { reloadEvents() }

        let cfg = self.cfg
        if cfg.atmosEnabled {
            let wantStation = !cfg.wxBase.isEmpty && due("station", every: 60, force: f)
            let wantForecast = due("forecast", every: 900, force: f)
            let wantAlerts = due("alerts", every: 300, force: f)
            Task {
                if wantStation { station = await Weather.fetchStation(base: cfg.wxBase) }
                let lat = cfg.lat ?? station?.lat, lon = cfg.lon ?? station?.lon
                guard let lat, let lon else { return }
                if wantForecast, let fc = await Weather.fetchForecast(lat: lat, lon: lon, cfg: cfg) { forecast = fc }
                if wantAlerts { alerts = await Weather.fetchAlerts(lat: lat, lon: lon) }
            }
        }

        if cfg.antigravityEnabled, !antigravityInFlight, due("antigravity", every: 120, force: f) {
            antigravityInFlight = true
            Task {
                let result = await AntigravityClient.fetch()
                antigravityInFlight = false
                switch result {
                case .success(let u):
                    antigravity = u
                    antigravityError = nil
                    AntigravityClient.saveCached(u)
                case .failure(let e):
                    antigravityError = e
                }
            }
        }

        if cfg.claudeEnabled, !claudePaused, !claudeInFlight, now >= claudeNextAttempt {
            claudeInFlight = true
            let gen = claudeGeneration
            let interval = cfg.claudeRefreshMinutes * 60
            let source = cfg.claudeSource
            Task {
                if source == .oauth {
                    // The menu shows this expiry too; it reuses this read rather than asking the Keychain again.
                    let cred = await ClaudeUsageClient.credential()
                    guard gen == claudeGeneration else { return }
                    if case .success(let c) = cred { claudeTokenExpiry = c.expiresAt }
                    let result = await ClaudeUsageClient.fetch(cred)
                    guard gen == claudeGeneration else { return }
                    claudeInFlight = false
                    handleClaudeResult(result, interval: interval)
                } else {
                    let cookies = await ClaudeCookieBridge.allCookies()
                    guard gen == claudeGeneration else { return }
                    var auth = ClaudeAuthStore.load()
                    // Adopt an existing claude.ai session from WebKit's shared cookie store on first run.
                    if !auth.isSignedIn, !auth.signedOut, let webCookie = ClaudeCookies.sessionCookie(in: cookies) {
                        auth.sessionKey = webCookie.value
                        auth.expiresAt = webCookie.expiresAt
                        ClaudeAuthStore.save(auth)
                    }
                    claudeAuth = auth
                    switch await ClaudeUsageClient.fetchWeb(auth: auth, cookies: cookies) {
                    case .success(let res):
                        guard gen == claudeGeneration else { return }
                        claudeInFlight = false
                        if let orgs = res.organizations { claudeOrganizations = orgs }
                        var updated = auth
                        var changed = false
                        if let org = res.organization,
                           updated.organizationId != org.uuid || updated.organizationName != org.name {
                            updated.organizationId = org.uuid
                            updated.organizationName = org.name
                            changed = true
                        }
                        if let renewed = res.renewedSession,
                           updated.sessionKey != renewed.key || updated.expiresAt != renewed.expiresAt {
                            updated.sessionKey = renewed.key
                            updated.expiresAt = renewed.expiresAt
                            changed = true
                        }
                        if changed {
                            ClaudeAuthStore.save(updated)
                            claudeAuth = updated
                        }
                        handleClaudeResult(.success(res.usage), interval: interval)
                    case .failure(let e):
                        guard gen == claudeGeneration else { return }
                        claudeInFlight = false
                        handleClaudeResult(.failure(e), interval: interval)
                    }
                }
            }
        }
    }

    private func handleClaudeResult(_ result: Result<ClaudeUsage, ClaudeLinkError>, interval: TimeInterval) {
        switch result {
        case .success(let u):
            usage = u
            usageError = nil
            claudeBackoff = 0
            ClaudeUsageClient.saveCached(u)
            claudeNextAttempt = Date().addingTimeInterval(interval)
        case .failure(let e):
            usageError = e
            switch e {
            case .denied, .notSignedIn, .unauthorized:
                // Wait for user sign-in, pasted key, or Reload rather than polling with rejected credentials.
                claudePaused = true
            case .cloudflareBlocked:
                // Never wipe sessionKey on a Cloudflare check; back off up to an hour.
                claudeBackoff = min(3600, max(interval, claudeBackoff * 2))
                claudeNextAttempt = Date().addingTimeInterval(claudeBackoff)
            case .rateLimited(let retryAfter):
                // The limit is shared with every Claude session on the account: wait at least
                // what the server asks, then double the wait on each repeat, up to an hour.
                claudeBackoff = min(3600, max(interval, claudeBackoff * 2))
                claudeNextAttempt = Date().addingTimeInterval(max(retryAfter ?? 0, claudeBackoff))
            case .expired, .noToken:
                // Only a local Keychain read; cheap to recheck soon after Claude Code renews its token.
                claudeNextAttempt = Date().addingTimeInterval(120)
            case .noOrganization, .http, .offline:
                claudeNextAttempt = Date().addingTimeInterval(interval)
            }
        }
    }

    func reloadEvents() {
        calendarStatus = calendar.status
        let listed = calendar.events(days: cfg.agendaDays, cfg: cfg)
            .filter { $0.end > Date() }
            .sorted { a, b in
                let da = startOfDay(max(a.start, now)), db = startOfDay(max(b.start, now))
                if da != db { return da < db }
                if a.allDay != b.allDay { return a.allDay }
                if a.start != b.start { return a.start < b.start }
                // Same slot: the copy that can join a call goes first, so de-duplication keeps it.
                return a.link != nil && b.link == nil
            }
        events = deduped(listed) { agendaKey(title: $0.title, start: $0.start, end: $0.end) }
    }

    // MARK: Derived

    var timedEvents: [AgendaEvent] { events.filter { !$0.allDay } }
    var currentEvent: AgendaEvent? { timedEvents.first { $0.start <= now && $0.end > now } }
    var nextEvent: AgendaEvent? { timedEvents.first { $0.start > now } }

    /// The meeting worth joining, for the menu: one in progress, or one starting within 10 minutes, that has a link.
    var joinable: AgendaEvent? { timedEvents.first(where: isJoinable) }

    /// Whether a row offers JOIN: it has a link, and it is in progress or starts within 10 minutes.
    func isJoinable(_ e: AgendaEvent) -> Bool {
        canJoin(start: e.start, end: e.end, allDay: e.allDay, hasLink: e.link != nil, now: now)
    }

    /// Show the Antigravity section once it has been seen running (the last reading stays up after it quits).
    var showTasks: Bool { cfg.tasksEnabled }
    var showComms: Bool { cfg.dax.enabled }
    var showAntigravity: Bool { cfg.antigravityEnabled && antigravity != nil }

    /// Show the Spotify section while Spotify is open with a track loaded.
    var showSpotify: Bool {
        guard cfg.spotifyEnabled, spotifyRunning, let s = spotify else { return false }
        return s.state != .stopped && !s.title.isEmpty
    }

    /// The MEDIA section (formerly AUDIO): Spotify while it has a track, or the video once VIDEO is chosen.
    var showMedia: Bool { MediaSection.shows(mode: cfg.media, spotifyShowing: showSpotify) || mediaExpansion > 0 }
    var showAudio: Bool { cfg.media == .audio && mediaExpansion == 0 && showSpotify }
    var showVideo: Bool { cfg.media == .video || mediaExpansion > 0 }

    var condition: Condition { Weather.condition(station: station, forecast: forecast, alerts: alerts) }

    func dayForecast(_ day: Date) -> DayForecast? { forecast?.days.first { sameDay($0.at, day) } }
}
