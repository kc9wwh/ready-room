import Foundation

/// The user's quick links and Library. Until the file exists, the browser block in config.json supplies both.
struct BrowserBookmarks: Codable, Equatable {
    var quickLinks: [BrowserLink]
    var library: [BrowserLibraryGroup]

    init(config: BrowserConfig) {
        quickLinks = config.quickLinks
        library = config.library
    }

    mutating func add(_ tab: BrowserTab) {
        guard let url = tab.url, !library.contains(where: { $0.links.contains(where: { $0.url == url }) }) else { return }
        let trimmed = tab.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? (url.host ?? url.absoluteString) : trimmed
        let link = BrowserLink(label: name.uppercased(), url: url)
        if library.isEmpty { library = [BrowserLibraryGroup(name: "BOOKMARKS", role: "info", links: [])] }
        let group = library[0]
        library[0] = BrowserLibraryGroup(name: group.name, role: group.role, links: group.links + [link])
    }

    func adding(_ tab: BrowserTab) -> BrowserBookmarks {
        var copy = self
        copy.add(tab)
        return copy
    }
}

struct BrowserBookmarksFile {
    static let standard = BrowserBookmarksFile(url: AppConfig.directory.appendingPathComponent("bookmarks.json"))
    let url: URL

    func load(fallback: BrowserConfig) -> BrowserBookmarks {
        guard let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(BrowserBookmarks.self, from: data) else {
            return BrowserBookmarks(config: fallback)
        }
        return saved
    }

    func save(_ bookmarks: BrowserBookmarks) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try writeBrowserJSON(encoder.encode(bookmarks), to: url)
    }
}

private struct BrowserSession: Codable {
    var tabs: [BrowserTab]
    var activeID: UUID?
}

/// The rail's open tabs. The drawer is transient; a hidden rail writes the same session as a visible one.
struct BrowserSessionFile {
    static let standard = BrowserSessionFile(url: AppConfig.directory.appendingPathComponent("browser-tabs.json"))
    let url: URL

    func load() -> BrowserTabSet {
        guard let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(BrowserSession.self, from: data) else { return BrowserTabSet() }
        let tabs = Array(saved.tabs.prefix(BrowserTabSet.maxTabs))
        let active = saved.activeID.flatMap { id in tabs.contains(where: { $0.id == id }) ? id : nil } ?? tabs.first?.id
        return BrowserTabSet(tabs: tabs, activeID: active)
    }

    func save(_ tabs: BrowserTabSet) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try writeBrowserJSON(encoder.encode(BrowserSession(tabs: tabs.tabs, activeID: tabs.activeID)), to: url)
    }
}

/// Saved URLs can carry private paths or query tokens, so neither the folder nor its JSON files are world-readable.
private func writeBrowserJSON(_ data: Data, to url: URL) throws {
    let fm = FileManager.default
    let directory = url.deletingLastPathComponent()
    try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    try data.write(to: url, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
}
