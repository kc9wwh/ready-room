import Foundation

/// What the address field makes of typed text, and how a tab is named on the rail and the bars.
enum BrowserAddress {
    static let searchBase = "https://www.google.com/search?q="

    /// A web address for typed text: http(s) URLs as they are, a bare host with https (http for localhost),
    /// anything else a search. Other schemes (javascript:, file:, data:, ...) are refused.
    static func resolve(_ typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return web(text) }
        let hasSpace = text.contains { $0.isWhitespace }
        if !hasSpace && looksLikeHost(lower) {
            let scheme = lower.hasPrefix("localhost") || lower.hasPrefix("127.0.0.1") ? "http://" : "https://"
            return web(scheme + text)
        }
        if hasForeignScheme(lower) { return nil }
        return search(text)
    }

    /// The tab's name: its page title, else its host without www., else NEW TAB. Uppercase, as the bars draw it.
    static func label(_ tab: BrowserTab) -> String {
        let title = tab.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title.uppercased() }
        guard let host = tab.url?.host, !host.isEmpty else { return "NEW TAB" }
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host).uppercased()
    }

    /// An http(s) URL with a host, or nil.
    static func web(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private static func search(_ text: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let q = text.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: searchBase + q)
    }

    /// "fleetdm.com/docs", "localhost:3000": a dotted name or localhost, with an optional port and path.
    private static func looksLikeHost(_ lower: String) -> Bool {
        let host = lower.split(separator: "/", maxSplits: 1).first.map(String.init) ?? lower
        let name = host.split(separator: ":", maxSplits: 1).first.map(String.init) ?? host
        if name == "localhost" { return true }
        guard name.contains("."), !name.hasPrefix("."), !name.hasSuffix(".") else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
    }

    /// "javascript:...", "file://...", "about:blank": a scheme that isn't the web's.
    private static func hasForeignScheme(_ lower: String) -> Bool {
        guard let colon = lower.firstIndex(of: ":") else { return false }
        let scheme = lower[..<colon]
        return !scheme.isEmpty && scheme.allSatisfy { $0.isLetter || $0.isNumber || "+.-".contains($0) }
    }
}
