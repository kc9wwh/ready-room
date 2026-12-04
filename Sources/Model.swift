import AppKit
import EventKit
import SwiftUI

/// Everything the panel shows, refreshed on its own schedule:
/// clock every 15 s · calendar every 60 s and on any change · station 60 s · forecast 15 min · alerts 5 min ·
/// Claude every `claude.refreshMinutes` (10 by default), backing off when the usage endpoint answers 429.
@MainActor
final class Model: ObservableObject {
    @Published var now = Date()
    @Published var cfg = AppConfig.load()
    @Published var station: StationReading?
    @Published var forecast: Forecast?
    @Published var alerts: [WxAlert] = []
    @Published var usage: ClaudeUsage? = ClaudeUsageClient.loadCached()
    @Published var usageError: ClaudeLinkError?
    @Published var events: [AgendaEvent] = []
    @Published var antigravity: AntigravityUsage?
    @Published var antigravityError: AntigravityError?
    @Published var calendarStatus: EKAuthorizationStatus = .notDetermined

    let calendar = CalendarSource()
    var onLayoutChange: (() -> Void)?

    private var lastRun: [String: Date] = [:]
    private var configStamp: Date? = AppConfig.modificationDate()
    private var timer: Timer?
    private var claudePaused = false
    private var claudeInFlight = false
    /// When the next usage request may go out, and how long the current 429 backoff is.
    @Published private(set) var claudeNextAttempt = Date.distantPast
    private var claudeBackoff: TimeInterval = 0

    var theme: Theme { Theme(name: cfg.theme, overrides: cfg.colors) }

    func start() {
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
        tick(force: true)
    }

    private func due(_ key: String, every: TimeInterval, force: Bool) -> Bool {
        if !force, let last = lastRun[key], now.timeIntervalSince(last) < every { return false }
        lastRun[key] = now
        return true
    }

    func refreshAll() {
        claudePaused = false
        claudeNextAttempt = .distantPast
        claudeBackoff = 0
        cfg = AppConfig.load()
        tick(force: true)
    }

    func tick(force: Bool = false) {
        now = Date()

        let stamp = AppConfig.modificationDate()
        if stamp != configStamp {
            configStamp = stamp
            cfg = AppConfig.load()
            onLayoutChange?()
            lastRun.removeAll()
        }
        let f = force || lastRun.isEmpty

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

        if cfg.antigravityEnabled, due("antigravity", every: 120, force: f) {
            Task {
                switch await AntigravityClient.fetch() {
                case .success(let u):
                    antigravity = u
                    antigravityError = nil
                case .failure(let e):
                    antigravityError = e
                }
            }
        }

        if cfg.claudeEnabled, !claudePaused, !claudeInFlight, now >= claudeNextAttempt {
            claudeInFlight = true
            let interval = cfg.claudeRefreshMinutes * 60
            Task {
                let result = await ClaudeUsageClient.fetch()
                claudeInFlight = false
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
                    case .denied:
                        // Don't keep re-asking the Keychain after a "Deny"; "Reload" in the menu tries again.
                        claudePaused = true
                    case .rateLimited(let retryAfter):
                        // The limit is shared with every Claude Code session on the account: wait at least
                        // what the server asks, then double the wait on each repeat, up to an hour.
                        claudeBackoff = min(3600, max(interval, claudeBackoff * 2))
                        claudeNextAttempt = Date().addingTimeInterval(max(retryAfter ?? 0, claudeBackoff))
                    case .expired, .noToken:
                        // Only a local Keychain read; cheap to recheck soon after Claude Code renews its token.
                        claudeNextAttempt = Date().addingTimeInterval(120)
                    case .http, .offline:
                        claudeNextAttempt = Date().addingTimeInterval(interval)
                    }
                }
            }
        }
    }

    func reloadEvents() {
        calendarStatus = calendar.status
        events = calendar.events(days: cfg.agendaDays, cfg: cfg)
            .filter { $0.end > Date() }
            .sorted { a, b in
                let da = startOfDay(max(a.start, now)), db = startOfDay(max(b.start, now))
                if da != db { return da < db }
                if a.allDay != b.allDay { return a.allDay }
                return a.start < b.start
            }
    }

    // MARK: Derived

    var timedEvents: [AgendaEvent] { events.filter { !$0.allDay } }
    var currentEvent: AgendaEvent? { timedEvents.first { $0.start <= now && $0.end > now } }
    var nextEvent: AgendaEvent? { timedEvents.first { $0.start > now } }

    /// The meeting worth joining: one in progress, or one starting within 10 minutes, that has a link.
    var joinable: AgendaEvent? {
        if let c = timedEvents.first(where: { $0.start <= now && $0.end > now && $0.link != nil }) { return c }
        if let n = timedEvents.first(where: { $0.start > now && $0.link != nil }), n.start.timeIntervalSince(now) < 600 { return n }
        return nil
    }

    /// Show the Antigravity section once it has been seen running (the last reading stays up after it quits).
    var showAntigravity: Bool { cfg.antigravityEnabled && antigravity != nil }

    var condition: Condition { Weather.condition(station: station, forecast: forecast, alerts: alerts) }

    func dayForecast(_ day: Date) -> DayForecast? { forecast?.days.first { sameDay($0.at, day) } }
}
