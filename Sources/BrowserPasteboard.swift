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

    /// Adds the HTML flavour when the pasteboard holds markdown, nil when it was left alone.
    static func addMarkdownHTML(to board: NSPasteboard) -> Saved? {
        guard board.types?.contains(.html) != true,
              let text = board.string(forType: .string),
              MissionMarkdown.looksLikeMarkdown(text) else { return nil }
        let saved = snapshot(board)
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString(MissionMarkdown.html(text), forType: .html)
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
