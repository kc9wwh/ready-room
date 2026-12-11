import Foundation

/// Where a paste gets the HTML flavour: Google Docs only.
///
/// Docs' "Paste from Markdown" can't read the clipboard in the drawer, so there the normal paste carries
/// the formatted text instead. Everywhere else ⌘V is left exactly as it was.
enum BrowserPasteTarget {
    static func allows(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https" else { return false }
        return url.host == "docs.google.com"
    }
}
