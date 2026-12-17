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
