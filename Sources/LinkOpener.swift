import AppKit

/// Where Ready Room sends the links its panels show: a web page to its browser drawer when that's on, otherwise
/// the system's browser; a file to Finder; `mission:<ID>` is left to the view that has a debrief to open.
@MainActor
enum LinkOpener {
    /// Opens a web page in Ready Room's browser drawer, returning false when it can't. Set by the app at launch.
    static var openInBrowser: ((URL) -> Bool)?

    static func open(_ target: String) {
        guard let link = LinkTarget(target) else { return }
        switch link {
        case .web(let url):
            if openInBrowser?(url) != true { NSWorkspace.shared.open(url) }
        case .file(let url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case .mission:
            break
        }
    }
}
