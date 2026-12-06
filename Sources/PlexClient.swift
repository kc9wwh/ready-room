import Foundation

// Plex PIN authentication, server discovery, On Deck / Continue Watching, and search over Plex's REST API.
// Auth tokens live exclusively in ~/.config/ready-room/plex.json (0600 permissions), never in config.json.

struct PlexAuth: Codable, Equatable {
    var clientID: String
    var token: String?
    var serverID: String?
}

enum PlexAuthStore {
    static let defaultURL = AppConfig.directory.appendingPathComponent("plex.json")

    static func load(url: URL = defaultURL) -> PlexAuth {
        if let data = try? Data(contentsOf: url),
           let auth = try? JSONDecoder().decode(PlexAuth.self, from: data),
           !auth.clientID.isEmpty {
            return auth
        }
        return PlexAuth(clientID: UUID().uuidString, token: nil, serverID: nil)
    }

    static func save(_ auth: PlexAuth, url: URL = defaultURL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(auth) else { return }
        try? data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: url.path)
    }
}

struct PlexPin: Equatable {
    let id: Int
    let code: String
}

struct PlexConnection: Equatable {
    let uri: String
    let local: Bool
    let relay: Bool
    let isHTTPS: Bool

    /// Local HTTPS -> local HTTP -> remote HTTPS -> remote HTTP -> relay.
    var priority: Int {
        if relay { return 4 }
        switch (local, isHTTPS) {
        case (true, true): return 0
        case (true, false): return 1
        case (false, true): return 2
        case (false, false): return 3
        }
    }
}

struct PlexServer: Equatable, Identifiable {
    let id: String
    let name: String
    let accessToken: String?
    let owned: Bool
    let connections: [PlexConnection]

    var orderedConnections: [PlexConnection] {
        connections.sorted { $0.priority < $1.priority }
    }
}

struct PlexItem: Equatable, Identifiable {
    let id: String
    let type: String
    let title: String
    let showTitle: String?
    let season: Int?
    let episode: Int?
    let year: Int?
    let durationMs: Int?
    let viewOffsetMs: Int?

    var primaryTitle: String {
        if type == "episode", let showTitle, !showTitle.isEmpty { return showTitle }
        return title
    }

    var subtitle: String {
        if type == "episode" {
            return (showTitle?.isEmpty == false) ? title : ""
        }
        return year.map(String.init) ?? ""
    }

    var badge: String {
        if type == "episode", let s = season, let e = episode {
            return String(format: "S%02dE%02d", s, e)
        }
        return type.uppercased()
    }

    var progress: Double? {
        guard let dur = durationMs, dur > 0, let off = viewOffsetMs, off > 0 else { return nil }
        return min(1, max(0, Double(off) / Double(dur)))
    }

    var timeText: String {
        guard let dur = durationMs, dur > 0 else { return "" }
        if let off = viewOffsetMs, off > 0, off < dur {
            return Self.formatDuration(ms: dur - off) + " LEFT"
        }
        return Self.formatDuration(ms: dur)
    }

    private static func formatDuration(ms: Int) -> String {
        let totalMinutes = max(1, (ms + 30_000) / 60_000)
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 && mins > 0 { return "\(hours)H \(mins)M" }
        if hours > 0 { return "\(hours)H" }
        return "\(mins)M"
    }
}

enum PlexAPIError: Error, LocalizedError {
    case unauthorized
    case noServers
    case unreachable
    case badResponse
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "PLEX SIGN-IN EXPIRED"
        case .noServers: return "NO PLEX SERVERS FOUND"
        case .unreachable: return "PLEX SERVER UNREACHABLE"
        case .badResponse: return "PLEX SENT AN ODD REPLY"
        case .http(let code): return "PLEX HTTP \(code)"
        }
    }
}

enum PlexAPI {
    private static let playableTypes: Set<String> = ["episode", "movie"]

    static func headers(clientID: String, token: String?) -> [String: String] {
        var h = [
            "Accept": "application/json",
            "X-Plex-Product": "Ready Room",
            "X-Plex-Version": "1.0",
            "X-Plex-Platform": "macOS",
            "X-Plex-Device": "Mac",
            "X-Plex-Client-Identifier": clientID,
        ]
        if let token, !token.isEmpty {
            h["X-Plex-Token"] = token
        }
        return h
    }

    static func authURL(clientID: String, code: String) -> URL {
        var c = URLComponents()
        c.queryItems = [
            URLQueryItem(name: "clientID", value: clientID),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "context[device][product]", value: "Ready Room"),
        ]
        let query = c.percentEncodedQuery ?? ""
        return URL(string: "https://app.plex.tv/auth#?\(query)")!
    }

    static func itemWebHash(serverID: String, ratingKey: String) -> String {
        let key = "/library/metadata/\(ratingKey)"
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
        return "#!/server/\(serverID)/details?key=\(encodedKey)"
    }

    static func itemWebURL(base: URL, serverID: String, ratingKey: String) -> URL {
        var text = base.absoluteString
        if let hashIndex = text.firstIndex(of: "#") {
            text = String(text[..<hashIndex])
        }
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: "\(text)/\(itemWebHash(serverID: serverID, ratingKey: ratingKey))") ?? base
    }

    static func navigateScript(hash: String) -> String {
        let escaped = (try? JSONSerialization.data(withJSONObject: [hash]))
            .flatMap { String(data: $0, encoding: .utf8) }
            .map { String($0.dropFirst().dropLast()) } ?? "\"\""
        return "window.location.hash = \(escaped); true"
    }

    // MARK: Parsers

    static func parsePin(_ data: Data) throws -> PlexPin {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = obj["id"] as? Int,
              let code = obj["code"] as? String, !code.isEmpty else {
            throw PlexAPIError.badResponse
        }
        return PlexPin(id: id, code: code)
    }

    static func parsePinToken(_ data: Data) throws -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlexAPIError.badResponse
        }
        guard let token = obj["authToken"] as? String, !token.isEmpty else { return nil }
        return token
    }

    static func parseServers(_ data: Data) throws -> [PlexServer] {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw PlexAPIError.badResponse
        }
        var servers: [PlexServer] = []
        for entry in list {
            let provides = (entry["provides"] as? String ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard provides.contains("server"),
                  let id = entry["clientIdentifier"] as? String, !id.isEmpty,
                  let name = entry["name"] as? String else { continue }
            let owned = (entry["owned"] as? Bool) ?? false
            let accessToken = (entry["accessToken"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let rawConns = (entry["connections"] as? [[String: Any]]) ?? []
            let conns: [PlexConnection] = rawConns.compactMap { c in
                guard let uri = c["uri"] as? String, !uri.isEmpty else { return nil }
                let local = (c["local"] as? Bool) ?? false
                let relay = (c["relay"] as? Bool) ?? false
                let isHTTPS = uri.lowercased().hasPrefix("https://")
                return PlexConnection(uri: uri, local: local, relay: relay, isHTTPS: isHTTPS)
            }
            servers.append(PlexServer(id: id, name: name, accessToken: accessToken, owned: owned, connections: conns))
        }
        return servers.sorted {
            if $0.owned != $1.owned { return $0.owned && !$1.owned }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func parseItems(_ data: Data) throws -> [PlexItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let container = root["MediaContainer"] as? [String: Any] else {
            throw PlexAPIError.badResponse
        }
        let metadata = (container["Metadata"] as? [[String: Any]]) ?? []
        return metadata.compactMap(parseMetadata)
    }

    static func parseSearchItems(_ data: Data) throws -> [PlexItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let container = root["MediaContainer"] as? [String: Any] else {
            throw PlexAPIError.badResponse
        }
        let hubs = (container["Hub"] as? [[String: Any]]) ?? []
        var items: [PlexItem] = []
        for hub in hubs {
            let hubType = (hub["type"] as? String ?? "").lowercased()
            if !hubType.isEmpty && !playableTypes.contains(hubType) { continue }
            let metadata = (hub["Metadata"] as? [[String: Any]]) ?? []
            for entry in metadata {
                if let item = parseMetadata(entry), playableTypes.contains(item.type) {
                    items.append(item)
                }
            }
        }
        return items
    }

    private static func parseMetadata(_ m: [String: Any]) -> PlexItem? {
        guard let id = m["ratingKey"] as? String, !id.isEmpty,
              let title = m["title"] as? String, !title.isEmpty else { return nil }
        let type = (m["type"] as? String ?? "item").lowercased()
        return PlexItem(
            id: id,
            type: type,
            title: title,
            showTitle: m["grandparentTitle"] as? String,
            season: m["parentIndex"] as? Int,
            episode: m["index"] as? Int,
            year: m["year"] as? Int,
            durationMs: m["duration"] as? Int,
            viewOffsetMs: m["viewOffset"] as? Int
        )
    }

    // MARK: Network

    static func createPin(clientID: String) async throws -> PlexPin {
        let url = URL(string: "https://plex.tv/api/v2/pins?strong=true")!
        let data = try await request(url: url, method: "POST", clientID: clientID, token: nil, timeout: 10)
        return try parsePin(data)
    }

    static func checkPin(_ pin: PlexPin, clientID: String) async throws -> String? {
        var comps = URLComponents(string: "https://plex.tv/api/v2/pins/\(pin.id)")!
        comps.queryItems = [URLQueryItem(name: "code", value: pin.code)]
        let data = try await request(url: comps.url!, method: "GET", clientID: clientID, token: nil, timeout: 10)
        return try parsePinToken(data)
    }

    static func fetchServers(clientID: String, token: String) async throws -> [PlexServer] {
        let url = URL(string: "https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1")!
        let data = try await request(url: url, method: "GET", clientID: clientID, token: token, timeout: 10)
        return try parseServers(data)
    }

    static func fetchOnDeck(server: PlexServer, clientID: String, fallbackToken: String) async throws -> (items: [PlexItem], workingURI: String) {
        let token = server.accessToken ?? fallbackToken
        var sawUnauthorized = false
        for conn in server.orderedConnections {
            let base = conn.uri.hasSuffix("/") ? String(conn.uri.dropLast()) : conn.uri
            guard let cwURL = URL(string: "\(base)/hubs/continueWatching/items?X-Plex-Container-Start=0&X-Plex-Container-Size=25") else { continue }
            do {
                let data = try await request(url: cwURL, method: "GET", clientID: clientID, token: token, timeout: 3.5)
                let cwItems = try parseItems(data)
                if !cwItems.isEmpty {
                    return (cwItems, base)
                }
                if let deckURL = URL(string: "\(base)/library/onDeck?X-Plex-Container-Start=0&X-Plex-Container-Size=25"),
                   let deckData = try? await request(url: deckURL, method: "GET", clientID: clientID, token: token, timeout: 3.5),
                   let deckItems = try? parseItems(deckData) {
                    return (deckItems, base)
                }
                return ([], base)
            } catch PlexAPIError.unauthorized {
                sawUnauthorized = true
            } catch {
                continue
            }
        }
        if sawUnauthorized { throw PlexAPIError.unauthorized }
        throw PlexAPIError.unreachable
    }

    static func search(query: String, serverURI: String, token: String, clientID: String) async throws -> [PlexItem] {
        var comps = URLComponents(string: "\(serverURI)/hubs/search")
        comps?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "15"),
        ]
        guard let url = comps?.url else { throw PlexAPIError.badResponse }
        let data = try await request(url: url, method: "GET", clientID: clientID, token: token, timeout: 8)
        return try parseSearchItems(data)
    }

    private static func request(url: URL, method: String, clientID: String, token: String?, timeout: TimeInterval) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        for (k, v) in headers(clientID: clientID, token: token) {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexAPIError.badResponse }
        if http.statusCode == 401 { throw PlexAPIError.unauthorized }
        guard (200...299).contains(http.statusCode) else { throw PlexAPIError.http(http.statusCode) }
        return data
    }
}
