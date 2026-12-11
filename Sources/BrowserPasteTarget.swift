import Foundation

/// Where a paste gets the HTML flavour, and at what size: Google Docs only.
///
/// Docs' "Paste from Markdown" can't read the clipboard in the drawer, so there the normal paste carries
/// the formatted text instead. Everywhere else ⌘V is left exactly as it was.
enum BrowserPasteTarget {
    /// Docs' default body size, for when the toolbar can't be read.
    static let defaultFontSize = 11.0
    /// Docs' largest font size.
    private static let maxFontSize = 400.0

    /// Reads the size at the caret from the Docs toolbar's font-size box; empty when nothing's there.
    static let fontSizeScript = "document.querySelector('#fontSizeSelect input')?.value ?? ''"

    static func allows(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https" else { return false }
        return url.host == "docs.google.com"
    }

    /// The point size `fontSizeScript` returned, nil when it isn't one (mixed sizes leave the box empty).
    static func fontSize(from result: Any?) -> Double? {
        guard let text = result as? String,
              let size = Double(text.trimmingCharacters(in: .whitespaces)),
              size > 0, size <= maxFontSize else { return nil }
        return size
    }
}
