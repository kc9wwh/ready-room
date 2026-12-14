import AppKit

/// Where Ready Room sends the links its panels show: a web page to the system's browser;
/// a file to Finder; `mission:<ID>` is left to the view that has a debrief to open.
@MainActor
enum LinkOpener {
    static func open(_ target: String) {
        guard let link = LinkTarget(target) else { return }
        switch link {
        case .web(let url):
            NSWorkspace.shared.open(url)
        case .file(let url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case .mission:
            break
        }
    }
}
