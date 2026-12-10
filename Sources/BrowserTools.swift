import Foundation

struct BrowserToolTab: Equatable {
    let id: UUID
    let window: String
    let active: Bool
    let url: URL?
    let title: String
}

/// The read-only browser surface Dax can call. Implementations and extraction run on the main actor.
@MainActor
protocol BrowserToolSource: AnyObject {
    func browserToolTabs() -> [BrowserToolTab]
    func browserToolPageText(id: UUID) async -> (tab: BrowserToolTab, text: String)?
}

enum BrowserTools {
    static let listTabs = "browser_list_tabs"
    static let pageText = "browser_page_text"

    static func handles(_ name: String) -> Bool { name == listTabs || name == pageText }

    @MainActor
    static func call(_ name: String, _ args: [String: Any], source: BrowserToolSource?) async -> (text: String, isError: Bool) {
        guard let source else { return ("The browser isn't available.", true) }
        switch name {
        case listTabs:
            return (json(source.browserToolTabs().map { fields($0) }), false)
        case pageText:
            guard let raw = args["id"] as? String, !raw.isEmpty else { return ("Missing id.", true) }
            guard let id = UUID(uuidString: raw) else { return ("id must be a tab UUID from browser_list_tabs.", true) }
            guard let page = await source.browserToolPageText(id: id) else { return ("No browser tab \(raw).", true) }
            var out = fields(page.tab)
            out["text"] = page.text
            return (json(out), false)
        default:
            return ("Unknown browser tool \(name).", true)
        }
    }

    private static func fields(_ tab: BrowserToolTab) -> [String: Any] {
        [
            "id": tab.id.uuidString,
            "window": tab.window,
            "active": tab.active,
            "url": tab.url?.absoluteString ?? "",
            "title": tab.title,
        ]
    }

    private static func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
