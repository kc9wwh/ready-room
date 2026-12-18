import Foundation

// The TXT pane's pure rules — Google Messages (messages.google.com/web) in the dock slot — kept out of
// the views so they can be tested without SwiftUI. The pane itself is MessagesModel and
// MessagesDockWindow; the geometry it sits in is shared with the Slack pane (SlackDockGeometry).

/// The TXT pane's words: its bottom bar, and where a link clicked in the page goes.
enum MessagesPane {
    /// The bottom bar's status: a real word while the page loads, never a blank segment.
    static func status(loaded: Bool) -> String {
        loaded ? "READY" : "CONNECTING"
    }

    /// Where a link clicked in the Messages page goes: `.stay` loads it in the page, `.external`
    /// hands it to the system (the default browser, or the app for a `mailto:`-style scheme),
    /// `.ignore` drops it. Google's own hosts — the page and its sign-in flow, which can start at
    /// any time when a session expires — stay; everything else leaves the pane, so a stray link
    /// can't strand it off Messages.
    enum LinkDestination: Equatable {
        case stay
        case external(URL)
        case ignore
    }

    static func linkDestination(url: URL?) -> LinkDestination {
        guard let url, let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return .ignore }
        if ["about", "blob", "data", "file", "javascript"].contains(scheme) { return .ignore }
        let host = url.host?.lowercased() ?? ""
        if (scheme == "http" || scheme == "https") && host.isEmpty { return .ignore }
        if host == "messages.google.com" || host == "accounts.google.com" { return .stay }
        return .external(url)
    }
}
