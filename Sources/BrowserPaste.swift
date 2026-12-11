import AppKit

/// Pasting markdown into a web page as formatted text.
///
/// WebKit lets a page read the clipboard only through its own native Paste prompt, so Google Docs'
/// "Paste from Markdown" command does nothing in the drawer (it works in Chrome, where the Docs Offline
/// extension can read the clipboard). A normal paste does work, and Docs reads the HTML flavour, so put
/// one beside the markdown for the length of the paste and then put the clipboard back. Only Docs gets
/// this: on every other page the paste is untouched.
enum BrowserPaste {
    /// Pastes into `web`, for the Edit menu's Paste.
    static func paste(_ sender: Any?, in web: BrowserWebView) {
        markdown(in: web) { _ = NSApp.sendAction(#selector(NSText.paste(_:)), to: web, from: sender) }
    }

    /// Runs a paste with the HTML flavour added when the page is Google Docs and the clipboard holds markdown.
    static func markdown(in web: BrowserWebView, _ paste: () -> Void) {
        guard BrowserPasteTarget.allows(web.url),
              let saved = BrowserPasteboard.addMarkdownHTML(to: .general) else {
            paste()
            return
        }
        paste()
        // The web process reads the pasteboard after the paste command returns; restore it once it has.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            BrowserPasteboard.restore(saved, on: .general)
        }
    }
}
