import Foundation

/// A GitHub repo's issue template, fetched as the repo has it now, for a mission's `issue_template` tool. Skills
/// carry their own copies, which go stale. Only GETs to raw.githubusercontent.com and the public contents API, with
/// no token, so the tool can read a public template and nothing else.
enum IssueTemplate {
    /// Answers a URL with its body and HTTP status.
    typealias Fetch = @Sendable (URL) async throws -> (Data, Int)
    static let maxBytes = 200_000
    static let folder = ".github/ISSUE_TEMPLATE"
    private static let extensions = [".md", ".yml", ".yaml"]

    static let live: Fetch = { url in
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("ready-room", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// The template's raw URL on the default branch, or nil when `repo` isn't owner/name or `name` isn't a plain
    /// file name. A name without .md, .yml or .yaml gets .md.
    static func url(repo: String, name: String) -> URL? {
        guard validRepo(repo), plain(name) else { return nil }
        let file = extensions.contains { name.hasSuffix($0) } ? name : name + ".md"
        return URL(string: "https://raw.githubusercontent.com/\(repo)/HEAD/\(folder)/\(file)")
    }

    /// The tool's answer: the template exactly as fetched, or a sentence saying what went wrong.
    static func answer(_ args: [String: Any], fetch: Fetch) async -> (text: String, isError: Bool) {
        guard let repo = args["repo"] as? String, !repo.isEmpty else { return ("Missing repo.", true) }
        guard let name = args["name"] as? String, !name.isEmpty else { return ("Missing name.", true) }
        guard validRepo(repo) else { return ("repo must be owner/name, like fleetdm/fleet.", true) }
        guard let url = url(repo: repo, name: name) else {
            return ("name must be the template's file name, like feature-request or bug-report.", true)
        }
        let fallback = "Use the template you have, and list that as an assumption."
        do {
            let (data, status) = try await fetch(url)
            switch status {
            case 200:
                guard data.count <= maxBytes, let text = String(data: data, encoding: .utf8) else {
                    return ("\(url.absoluteString) isn't a template: it's too big or not text. \(fallback)", true)
                }
                return (text, false)
            case 404:
                return (await notFound(repo: repo, name: name, fetch: fetch), true)
            default:
                return ("GitHub answered \(status) for \(url.absoluteString). \(fallback)", true)
            }
        } catch {
            return ("Couldn't reach GitHub for \(url.absoluteString): \(error.localizedDescription). \(fallback)", true)
        }
    }

    /// Names the templates the repo does have, so the mission can ask again.
    private static func notFound(repo: String, name: String, fetch: Fetch) async -> String {
        let none = "No template \(name) in \(repo)'s \(folder)."
        guard let list = URL(string: "https://api.github.com/repos/\(repo)/contents/\(folder)"),
              let (data, status) = try? await fetch(list), status == 200,
              let entries = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return none }
        let names = entries.compactMap { entry -> String? in
            guard entry["type"] as? String == "file", let file = entry["name"] as? String,
                  !file.hasPrefix("config."), extensions.contains(where: { file.hasSuffix($0) }) else { return nil }
            return file.hasSuffix(".md") ? String(file.dropLast(3)) : file
        }
        return names.isEmpty ? none : "\(none) Its templates: \(names.sorted().joined(separator: ", "))."
    }

    private static func validRepo(_ repo: String) -> Bool {
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 && parts.allSatisfy(plain)
    }

    /// Letters, digits, ".", "_" and "-", and not "." or "..", so it can't step out of its folder.
    private static func plain(_ part: String) -> Bool {
        part.range(of: #"^[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil && part != "." && part != ".."
    }
}
