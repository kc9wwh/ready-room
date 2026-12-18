import AppKit
import ApplicationServices
import CoreGraphics

// The QUICK launcher pills' app controls: T3 Code, the system's default browser, Finder and configured
// apps. Thin AppKit glue like LinkOpener — what each pill does lives here, because it is a couple of
// NSWorkspace calls (and, for the toggle-down, one Accessibility call). Each pill launches, fronts or
// restores its app, and minimizes it when it's already the app in front.

@MainActor
enum QuickLaunch {
    /// The WEB pill's toggle. When the browser is down, or running but not in front (or fronted with
    /// every window already minimized), Launch Services' open launches, fronts and restores it. When
    /// it's fronted with a visible window, the click minimizes that window to the Dock instead
    /// (Accessibility's AXMinimized). The first minimizing click asks for the Accessibility grant;
    /// until it's given, the browser simply stays fronted.
    static func openDefaultBrowser() {
        guard let url = defaultBrowserURL() else { return }
        if minimizeIfInFront(runningApplication(matching: url)) { return }
        NSWorkspace.shared.open(url)
    }

    /// The CODE pill's toggle. Launch Services knows where T3 Code is; the well-known app paths
    /// cover a copy the system hasn't registered.
    static func openT3Code() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: T3CodeApp.bundleIdentifier)
                ?? T3CodeApp.existingApplicationURL() else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: T3CodeApp.bundleIdentifier).first
            ?? workspace.runningApplications.first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
        if minimizeIfInFront(running) { return }
        workspace.open(url)
    }

    /// A configured QUICK app: minimize its focused visible window when it's in front, otherwise ask
    /// Launch Services to launch, front or restore it. Its bundle ID supplies both halves of the toggle.
    static func openApp(bundleID: String) {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
            ?? workspace.runningApplications.first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
        if minimizeIfInFront(running) { return }
        workspace.open(url)
    }

    /// Finder to front when it holds a window — reopening restores a minimized one rather than
    /// opening a duplicate — and otherwise a window at the home folder, which also launches Finder
    /// when it isn't running. Repeated taps never stack windows: once one is open, the front path
    /// takes over. When Finder is already in front with a visible window, the click minimizes it.
    static func openFiles() {
        let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" })
        if minimizeIfInFront(finder) { return }
        if let finder, holdsWindow(finder),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder") {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
    }

    /// The shared toggle-down: if the app is in front with a visible window, minimize that window to
    /// the Dock and say so; false tells the caller to do its launch/front/restore path instead.
    private static func minimizeIfInFront(_ app: NSRunningApplication?) -> Bool {
        guard let app, isInFront(app) else { return false }
        minimizeFocusedWindow(of: app)
        return true
    }

    /// Whether the app is the one in front, with a visible window. Clicking the side panel activates
    /// Ready Room (and so takes frontmost) before the button action runs, so while Ready Room is
    /// frontmost the app still counts as in front when it owns the topmost ordinary window beneath
    /// the panel — the app the user was looking at when they clicked.
    private static func isInFront(_ app: NSRunningApplication) -> Bool {
        guard holdsVisibleWindow(app) else { return false }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if front == app.processIdentifier { return true }
        guard front == ProcessInfo.processInfo.processIdentifier else { return false }
        return topmostOtherWindowOwnerPID() == app.processIdentifier
    }

    /// The owner of the frontmost ordinary (layer 0) on-screen window that isn't ours: the app
    /// sitting right beneath Ready Room's floating panel. The window list runs front to back.
    private static func topmostOtherWindowOwnerPID() -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let me = ProcessInfo.processInfo.processIdentifier
        for entry in list {
            guard let owner = entry[kCGWindowOwnerPID as String] as? pid_t, owner != me,
                  let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            return owner
        }
        return nil
    }

    /// The app Launch Services would hand an https link to — the default browser.
    static func defaultBrowserURL() -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://www.google.com")!)
    }

    private static func runningApplication(matching url: URL) -> NSRunningApplication? {
        let wanted = url.standardizedFileURL
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == wanted }
    }

    /// Whether an app holds an ordinary window, on screen or minimized (layer 0): real windows, not
    /// the desktop, the menu bar or a popover. Minimized windows count, so the pill restores them
    /// rather than opening a duplicate.
    static func holdsWindow(_ app: NSRunningApplication) -> Bool { holdsWindow(app, onScreenOnly: false) }

    /// The on-screen variant for the launcher toggles: a visible window, not one minimized to the Dock.
    private static func holdsVisibleWindow(_ app: NSRunningApplication) -> Bool {
        holdsWindow(app, onScreenOnly: true)
    }

    private static func holdsWindow(_ app: NSRunningApplication, onScreenOnly: Bool) -> Bool {
        let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly] : []
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return list.contains {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier
                && ($0[kCGWindowLayer as String] as? Int) == 0
        }
    }

    /// Minimizes the app's focused window to the Dock (AXMinimized). Needs the Accessibility grant:
    /// the first click that gets here prompts once and otherwise does nothing, so an ungranted
    /// launcher click just leaves the app fronted.
    private static func minimizeFocusedWindow(of app: NSRunningApplication) {
        guard AXIsProcessTrusted() else {
            let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(prompt)
            return
        }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return }
        _ = AXUIElementSetAttributeValue(window as! AXUIElement, kAXMinimizedAttribute as CFString,
                                         kCFBooleanTrue as CFTypeRef)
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

/// Running states for the user-configured QUICK apps, keyed by bundle ID. One pair of workspace
/// observers covers the whole set; config changes replace the set and recompute without polling.
@MainActor
final class QuickAppStatusMonitor {
    private var apps: [QuickAppConfig] = []
    private(set) var running: [String: Bool] = [:] {
        didSet { if running != oldValue { onChange?(running) } }
    }
    var onChange: (([String: Bool]) -> Void)?
    private var observers: [NSObjectProtocol] = []

    func start(apps: [QuickAppConfig]) {
        self.apps = apps
        guard !apps.isEmpty else {
            removeObservers()
            running = [:]
            return
        }
        if observers.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.recompute() }
                })
            }
        }
        recompute()
    }

    func stop() {
        apps = []
        removeObservers()
        running = [:]
    }

    private func removeObservers() {
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
    }

    private func recompute() {
        var next: [String: Bool] = [:]
        for app in apps {
            next[app.bundleID] = !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
        }
        running = next
    }
}
