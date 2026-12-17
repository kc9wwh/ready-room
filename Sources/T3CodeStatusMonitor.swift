import AppKit
import Foundation

/// Watches T3 Code's process and local database for the T3 CODE QUICK pill. Polling only runs
/// while the side panel is visible, plus once on reveal and on T3 Code launch/terminate.
@MainActor
final class T3CodeStatusMonitor {
    var onChange: ((T3CodeQuickState) -> Void)?

    private let tracker: T3CodeStatusTracker
    private let databasePath: String
    private let pollInterval: TimeInterval
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var started = false
    private var active = false
    private var reading = false
    private(set) var state: T3CodeQuickState = .notRunning

    init(databasePath: String? = nil,
         defaults: UserDefaults = .standard,
         pollInterval: TimeInterval = 2) {
        self.tracker = T3CodeStatusTracker(store: T3CodeAcknowledgementStore(defaults: defaults))
        self.databasePath = databasePath ?? (NSHomeDirectory() + "/.t3/userdata/statev2.sqlite")
        self.pollInterval = pollInterval
    }

    func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == T3CodeApp.bundleIdentifier else { return }
                Task { @MainActor in self?.refresh() }
            }
            observers.append(token)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        let center = NSWorkspace.shared.notificationCenter
        for token in observers { center.removeObserver(token) }
        observers.removeAll()
        started = false
    }

    /// The side panel is out: read immediately and keep polling; hidden: stop the timer.
    func setActive(_ active: Bool) {
        guard self.active != active else { return }
        self.active = active
        if active {
            if timer == nil { startTimer() }
            refresh()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    /// The user clicked the pill: clear any unseen done/fault states; approvals stay until T3 resolves them.
    func acknowledge() {
        publish(tracker.acknowledge())
    }

    func refresh() {
        let running = Self.isRunning()
        guard running else {
            publish(tracker.update(appRunning: false, snapshot: nil))
            return
        }
        guard !reading else { return }
        reading = true
        let path = databasePath
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let snapshot = T3CodeSQLiteReader.readSnapshot(atPath: path)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.started else { return }
                    self.reading = false
                    let stillRunning = Self.isRunning()
                    let next = self.tracker.update(appRunning: stillRunning, snapshot: stillRunning ? snapshot : nil)
                    self.publish(next)
                }
            }
        }
    }

    private func startTimer() {
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func publish(_ next: T3CodeQuickState) {
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    private static func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: T3CodeApp.bundleIdentifier).isEmpty
    }
}
