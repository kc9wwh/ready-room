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

    // MARK: Unread detection

    /// The snapshot the Messages page probe posts: the URL, title, a short visible-text sample on
    /// non-app screens, the conversation list's unread row count when mounted, and the favicon URL
    /// plus whether it looks badged. Missing or unknown fields decode as nil.
    struct UnreadProbe: Codable, Equatable {
        var url: String?
        var title: String?
        var text: String?
        var listPresent: Bool?
        var unreadRows: Int?
        var favicon: String?
        var faviconBadged: Bool?
    }

    static func decodeProbe(_ data: Data) -> UnreadProbe? {
        try? JSONDecoder().decode(UnreadProbe.self, from: data)
    }

    /// Whether the page is a sign-in wall, the QR pairing screen, or the "Messages is open in
    /// another browser — Use here" takeover screen rather than the client.
    static func needsSignIn(url: String, title: String, text: String) -> Bool {
        let u = url.lowercased()
        let t = title.lowercased()
        let b = text.lowercased()
        if let host = URL(string: url)?.host?.lowercased(),
           host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
            return true
        }
        if u.contains("/web/authentication") || u.contains("/signin") || u.contains("/login") {
            return true
        }
        if t.contains("sign in") || t.contains("sign-in") { return true }
        if b.contains("sign in to messages") { return true }
        if b.contains("scan the qr code") || (b.contains("pair your phone") && b.contains("qr")) {
            return true
        }
        if b.contains("messages is open in another") { return true }
        if b.contains("use here") && (b.contains("another browser") || b.contains("another tab")
            || b.contains("another window")) {
            return true
        }
        return false
    }

    /// A leading or trailing "(N)" badge in the page title, as browser titles show it.
    static func titleBadge(_ title: String) -> Int? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        func number(_ s: Substring) -> Int? {
            guard !s.isEmpty, s.allSatisfy(\.isNumber) else { return nil }
            return Int(s)
        }
        if trimmed.hasPrefix("("), let close = trimmed.firstIndex(of: ")") {
            return number(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
        }
        if trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") {
            return number(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
        }
        return nil
    }

    /// The unread state from a probe snapshot, or nil when the snapshot can't be trusted (sign-in,
    /// pairing or takeover screen, or malformed payload) so failures never blink. A mounted
    /// conversation list wins — its row count clears when messages are read on the phone; without
    /// the list (a single thread at the pane's 500 pt width) the title badge and favicon decide.
    static func parseUnread(probe: UnreadProbe) -> Bool? {
        let url = probe.url ?? ""
        let title = probe.title ?? ""
        let text = probe.text ?? ""
        if needsSignIn(url: url, title: title, text: text) { return nil }
        if probe.listPresent == true, let rows = probe.unreadRows {
            return rows > 0
        }
        if let badge = titleBadge(title), badge > 0 { return true }
        return probe.faviconBadged == true
    }

    static func parseUnread(_ data: Data) -> Bool? {
        guard let probe = decodeProbe(data) else { return nil }
        return parseUnread(probe: probe)
    }
}
