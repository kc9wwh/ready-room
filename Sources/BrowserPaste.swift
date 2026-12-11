import AppKit
import WebKit

/// Pasting markdown into Google Docs as formatted text.
///
/// WebKit lets a page read the clipboard only through its own native Paste prompt, so Docs' "Paste from
/// Markdown" command does nothing in the drawer (it works in Chrome, where the Docs Offline extension can
/// read the clipboard). A normal paste does work, and Docs reads the HTML flavour, so put one beside the
/// markdown for the length of the paste and then put the clipboard back. The HTML takes the font size at
/// the caret, read from the Docs toolbar. Every other page, and any clipboard without markdown, pastes as usual.
@MainActor
enum BrowserPaste {
    /// A paste waiting on the page's font size; a second ⌘V meanwhile is dropped rather than doubled.
    private static var pending = false

    /// Whether `web` gets the formatted paste: Docs, with markdown on the clipboard.
    static func converts(in web: BrowserWebView) -> Bool {
        BrowserPasteTarget.allows(web.url) && BrowserPasteboard.markdown(on: .general) != nil
    }

    /// Pastes into `web`, formatted when `converts(in:)`, for ⌘V and the Edit menu's Paste.
    static func paste(_ sender: Any?, in web: BrowserWebView) {
        let send = { _ = NSApp.sendAction(#selector(NSText.paste(_:)), to: web, from: sender) }
        guard converts(in: web) else { return send() }
        guard !pending else { return }
        pending = true
        web.evaluateJavaScript(BrowserPasteTarget.fontSizeScript) { result, _ in
            pending = false
            let size = BrowserPasteTarget.fontSize(from: result) ?? BrowserPasteTarget.defaultFontSize
            guard let saved = BrowserPasteboard.addMarkdownHTML(to: .general, fontSize: size) else { return send() }
            send()
            // The web process reads the pasteboard after the paste command returns; restore it once it has.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                BrowserPasteboard.restore(saved, on: .general)
            }
        }
    }
}
