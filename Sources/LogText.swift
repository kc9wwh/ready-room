import Foundation

/// Her reply as LOG shows it. A Markdown link reads as its label and opens on a click; a bare URL, or a link named
/// by its own URL, reads as its host with ↗; bold, italics and code show as styles, not marks. The voice reads the
/// same reply through `SpeechText`.
enum LogText {
    /// `[label](url)`, the URL allowed one level of balanced parentheses.
    private static let markdownLink = try! NSRegularExpression(pattern: #"\[([^\]\n]*)\]\(<?(https?://(?:[^\s()<>]|\([^\s()<>]*\))+)>?\)"#)
    private static let bareURL = try! NSRegularExpression(pattern: #"https?://(?:[^\s()<>]|\([^\s()<>]*\))+"#)
    private static let trailing = CharacterSet(charactersIn: ".,;:!?'\"")

    static func attributed(_ reply: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markLinks(reply), options: options)) ?? AttributedString(reply)
    }

    /// The reply with every bare URL turned into a Markdown link named by its host.
    private static func markLinks(_ text: String) -> String {
        let ns = text as NSString
        var out = "", last = 0
        for m in markdownLink.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += markBare(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            let label = ns.substring(with: m.range(at: 1)), target = ns.substring(with: m.range(at: 2))
            let named = bareURL.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length))?.range
                == NSRange(location: 0, length: (label as NSString).length)
            out += "[\(named ? host(target) : label)](<\(target)>)"
            last = m.range.location + m.range.length
        }
        return out + markBare(ns.substring(from: last))
    }

    private static func markBare(_ text: String) -> String {
        let ns = text as NSString
        var out = "", last = 0
        for m in bareURL.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var url = ns.substring(with: m.range)
            while let end = url.unicodeScalars.last, trailing.contains(end) { url.removeLast() }
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last)) + "[\(host(url))](<\(url)>)"
            last = m.range.location + (url as NSString).length
        }
        return out + ns.substring(from: last)
    }

    /// "github.com ↗" for https://github.com/…, without a leading www.
    private static func host(_ url: String) -> String {
        guard var host = URL(string: url)?.host, !host.isEmpty else { return url }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        // Kept on one line with its host.
        return "\(host)\u{00A0}↗"
    }
}
