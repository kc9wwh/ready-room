import AppKit
import CoreGraphics

// The QUICK WEB and FILES pills' launchers: the system's default browser and Finder. Thin AppKit glue
// like LinkOpener — what each pill does lives here, because it is a couple of NSWorkspace calls.

@MainActor
enum QuickLaunch {
    /// The default browser: fronted when it's running, launched when it isn't.
    static func openDefaultBrowser() {
        guard let url = defaultBrowserURL() else { return }
        if let running = runningApplication(matching: url) {
            running.activate(options: [])
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Finder to front when it holds a window; otherwise a window at the home folder, which also
    /// launches Finder when it isn't running. Repeated taps never stack windows: once one is open,
    /// the front path takes over.
    static func openFiles() {
        if let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }),
           holdsWindow(finder) {
            finder.activate(options: [])
            return
        }
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
    }

    /// The app Launch Services would hand an https link to — the default browser.
    static func defaultBrowserURL() -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://www.google.com")!)
    }

    private static func runningApplication(matching url: URL) -> NSRunningApplication? {
        let wanted = url.standardizedFileURL
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == wanted }
    }

    /// Whether an app holds an ordinary on-screen window (layer 0): real windows, not the desktop,
    /// the menu bar or a popover.
    static func holdsWindow(_ app: NSRunningApplication) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return list.contains {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier
                && ($0[kCGWindowLayer as String] as? Int) == 0
        }
    }
}

/// Whether the default browser is running, for the WEB pill: recomputed on app launches and
/// terminations (NSWorkspace's notifications), so the pill lights when the browser comes up and dims
/// when it quits. No polling. The browser is re-resolved each time, so changing the default follows
/// along. The pattern is T3CodeStatusMonitor's: a callback the controller mirrors into panel state.
@MainActor
final class BrowserStatusMonitor {
    private(set) var running = false {
        didSet { if running != oldValue { onChange?(running) } }
    }
    /// Hands the running state to the owner when it changes.
    var onChange: ((Bool) -> Void)?
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        recompute()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.recompute() }
            })
        }
    }

    func stop() {
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
    }

    private func recompute() {
        guard let url = QuickLaunch.defaultBrowserURL() else {
            running = false
            return
        }
        let wanted = url.standardizedFileURL
        running = NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.standardizedFileURL == wanted }
    }
}
