import Foundation

/// What a link a mission or panel hands back points at: a web page, a file on disk, or a mission's debrief display.
enum LinkTarget: Equatable {
    case web(URL)
    case file(URL)
    case mission(String)

    init?(_ target: String) {
        let text = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("mission:") {
            let id = String(text.dropFirst("mission:".count))
            guard !id.isEmpty else { return nil }
            self = .mission(id)
            return
        }
        if text.hasPrefix("/") || text.hasPrefix("~") {
            self = .file(URL(fileURLWithPath: (text as NSString).expandingTildeInPath))
            return
        }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return nil }
        self = .web(url)
    }
}
