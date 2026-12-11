import AppKit

/// The pasteboard half of BrowserPaste: markdown goes on with an HTML flavour beside it, and comes back.
/// Split out from the web view so the clipboard round trip can be tested on a named pasteboard.
enum BrowserPasteboard {
    struct Saved {
        /// Each item's types and their data, taken before the pasteboard is cleared.
        var items: [[NSPasteboard.PasteboardType: Data]]
        /// The pasteboard's change count while the HTML version is on it.
        var change: Int
    }

    /// The markdown on the pasteboard, nil when there's none or it already carries HTML.
    static func markdown(on board: NSPasteboard) -> String? {
        guard board.types?.contains(.html) != true,
              let text = board.string(forType: .string),
              MissionMarkdown.looksLikeMarkdown(text) else { return nil }
        return text
    }

    /// Adds the HTML flavour at `fontSize` points when the pasteboard holds markdown, nil when it was left
    /// alone. The size is set explicitly because WebKit otherwise stamps its own 12pt default on the paste.
    static func addMarkdownHTML(
        to board: NSPasteboard, fontSize: Double = BrowserPasteTarget.defaultFontSize
    ) -> Saved? {
        guard let text = markdown(on: board) else { return nil }
        let saved = snapshot(board)
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString(html(text, fontSize: fontSize), forType: .html)
        board.writeObjects([item])
        return Saved(items: saved, change: board.changeCount)
    }

    /// Puts the old contents back, unless something else has taken the pasteboard since.
    static func restore(_ saved: Saved, on board: NSPasteboard) {
        guard board.changeCount == saved.change else { return }
        board.clearContents()
        let items = saved.items.map { entry -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        }
        board.writeObjects(items)
    }

    private static func html(_ text: String, fontSize: Double) -> String {
        let size = fontSize.rounded() == fontSize ? String(Int(fontSize)) : String(fontSize)
        return "<div style=\"font-size:\(size)pt\">" + MissionMarkdown.html(text) + "</div>"
    }

    /// The pasteboard's items as data: an item can't be written back to a pasteboard it came from.
    private static func snapshot(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).map { item in
            var entry: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { entry[type] = data }
            }
            return entry
        }
    }
}
