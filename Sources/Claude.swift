import Foundation

struct UsageWindow: Codable { let utilization: Double; let resetsAt: Date? }

/// Allocated extra usage ("usage credits"), in dollars: what's spent this month out of the allocation.
struct UsageCredits: Codable, Equatable {
    let used: Double
    let limit: Double
    /// Percent used as the API reports it; nil when the response leaves it out.
    let utilization: Double?

    var percent: Double {
        if let utilization { return utilization }
        return limit > 0 ? used / limit * 100 : 0
    }
}

struct ClaudeUsage: Codable {
    let session: UsageWindow?
    let weekly: UsageWindow?
    /// nil for accounts without allocated usage credits, including cached readings written before this field.
    let credits: UsageCredits?
    let fetchedAt: Date

    init(session: UsageWindow?, weekly: UsageWindow?, credits: UsageCredits? = nil, fetchedAt: Date) {
        self.session = session
        self.weekly = weekly
        self.credits = credits
        self.fetchedAt = fetchedAt
    }
}

enum ClaudeSource: String, Codable, Equatable, CaseIterable {
    case web
    case oauth

    init(config value: Any?) {
        guard let s = value as? String else { self = .web; return }
        self = ClaudeSource(rawValue: s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .web
    }

    var literal: String { "\"\(rawValue)\"" }

    var menuTitle: String {
        switch self {
        case .web: return "claude.ai"
        case .oauth: return "Claude Code (OAuth)"
        }
    }
}

enum ClaudeLinkError: Error, Equatable {
    case noToken                         // Claude Code isn't logged in with a Claude plan
    case denied                          // the person declined the Keychain prompt
    case expired                         // Claude Code's token lapsed; Claude Code renews it when next used
    case notSignedIn                     // no claude.ai session key is stored
    case unauthorized                    // claude.ai rejected the session key (401/403)
    case cloudflareBlocked               // claude.ai returned a Cloudflare challenge
    case noOrganization                  // claude.ai account has no organization
    case rateLimited(retryAfter: TimeInterval?)
    case http(Int)
    case offline
}

struct ClaudeOrganization: Codable, Equatable {
    let uuid: String
    let name: String
    let capabilities: [String]

    init(uuid: String, name: String, capabilities: [String]) {
        self.uuid = uuid
        self.name = name
        self.capabilities = capabilities
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try c.decode(String.self, forKey: .uuid)
        name = (try c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        capabilities = (try c.decodeIfPresent([String].self, forKey: .capabilities)) ?? []
    }

    /// Keeps `current` if it still belongs to the account; otherwise prefers chat-capable orgs over API-only ones.
    static func preferred(from organizations: [ClaudeOrganization], current: String? = nil) -> ClaudeOrganization? {
        if let current, !current.isEmpty, let match = organizations.first(where: { $0.uuid == current }) {
            return match
        }
        return organizations.first(where: { $0.capabilities.contains("chat") }) ?? organizations.first
    }
}

struct ClaudeAuth: Codable, Equatable {
    var sessionKey: String?
    var expiresAt: Date?
    var organizationId: String?
    var organizationName: String?
    var signedOut: Bool = false

    var isSignedIn: Bool { !(sessionKey ?? "").isEmpty }

    init(sessionKey: String? = nil, expiresAt: Date? = nil,
         organizationId: String? = nil, organizationName: String? = nil, signedOut: Bool = false) {
        self.sessionKey = sessionKey
        self.expiresAt = expiresAt
        self.organizationId = organizationId
        self.organizationName = organizationName
        self.signedOut = signedOut
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionKey = try c.decodeIfPresent(String.self, forKey: .sessionKey)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        organizationId = try c.decodeIfPresent(String.self, forKey: .organizationId)
        organizationName = try c.decodeIfPresent(String.self, forKey: .organizationName)
        signedOut = (try c.decodeIfPresent(Bool.self, forKey: .signedOut)) ?? false
    }
}

/// Session credentials live exclusively in ~/.config/ready-room/claude.json (0600 permissions), never in config.json.
enum ClaudeAuthStore {
    static let defaultURL = AppConfig.directory.appendingPathComponent("claude.json")

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func load(url: URL = defaultURL) -> ClaudeAuth {
        guard let data = try? Data(contentsOf: url),
              let auth = try? decoder().decode(ClaudeAuth.self, from: data) else {
            return ClaudeAuth()
        }
        return auth
    }

    static func save(_ auth: ClaudeAuth, url: URL = defaultURL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? encoder().encode(auth) else { return }
        try? data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: url.path)
    }

    static func clear(url: URL = defaultURL) {
        save(ClaudeAuth(signedOut: true), url: url)
    }
}

enum ClaudeSessionKey {
    enum ValidationError: Error, Equatable, LocalizedError {
        case empty, invalidPrefix, tooShort, tooLong, invalidCharacters

        var errorDescription: String? {
            switch self {
            case .empty: return "Session key cannot be empty."
            case .invalidPrefix: return "Session key must start with 'sk-ant-'."
            case .tooShort: return "Session key is too short."
            case .tooLong: return "Session key is too long."
            case .invalidCharacters: return "Session key contains invalid characters or format."
            }
        }
    }

    private static let prefix = "sk-ant-"
    private static let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")

    @discardableResult
    static func validate(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ValidationError.empty }
        guard trimmed.hasPrefix(prefix) else { throw ValidationError.invalidPrefix }
        guard trimmed.count >= 20 else { throw ValidationError.tooShort }
        guard trimmed.count <= 1000 else { throw ValidationError.tooLong }
        for scalar in trimmed.unicodeScalars {
            guard allowed.contains(scalar) else { throw ValidationError.invalidCharacters }
        }
        let rest = trimmed.dropFirst(prefix.count)
        guard rest.contains("-") || rest.contains("_") else { throw ValidationError.invalidCharacters }
        return trimmed
    }
}

/// Builds deterministic Cookie headers (sessionKey + Cloudflare clearance cookies) and parses Set-Cookie renewals.
enum ClaudeCookies {
    static let clearanceNames: Set<String> = ["cf_clearance", "__cf_bm", "anthropic-device-id"]

    static func matchesHost(_ cookie: HTTPCookie, host: String) -> Bool {
        let h = host.lowercased()
        let d = cookie.domain.lowercased()
        guard !h.isEmpty, !d.isEmpty else { return false }
        if d.hasPrefix(".") {
            let bare = String(d.dropFirst())
            return h == bare || h.hasSuffix("." + bare)
        }
        return h == d
    }

    static func clearanceCookies(host: String, in jar: [HTTPCookie], now: Date = Date()) -> [HTTPCookie] {
        var byName: [String: HTTPCookie] = [:]
        for cookie in jar {
            guard clearanceNames.contains(cookie.name), matchesHost(cookie, host: host) else { continue }
            if let exp = cookie.expiresDate, exp < now { continue }
            if let current = byName[cookie.name], !isFresher(cookie, than: current) { continue }
            byName[cookie.name] = cookie
        }
        return byName.values.sorted { $0.name < $1.name }
    }

    static func cookieHeader(sessionKey: String, url: URL, jar: [HTTPCookie], now: Date = Date()) -> String {
        var pairs = ["sessionKey=\(sessionKey)"]
        for c in clearanceCookies(host: url.host ?? "", in: jar, now: now) {
            pairs.append("\(c.name)=\(c.value)")
        }
        return pairs.joined(separator: "; ")
    }

    static func sessionCookie(in jar: [HTTPCookie], host: String = "claude.ai", now: Date = Date()) -> (value: String, expiresAt: Date?)? {
        var best: HTTPCookie?
        var bestValue: String?
        for cookie in jar {
            guard cookie.name == "sessionKey", matchesHost(cookie, host: host) else { continue }
            if let exp = cookie.expiresDate, exp < now { continue }
            guard let valid = try? ClaudeSessionKey.validate(cookie.value) else { continue }
            if let current = best, !isFresher(cookie, than: current) { continue }
            best = cookie
            bestValue = valid
        }
        guard let bestValue else { return nil }
        return (bestValue, best?.expiresDate)
    }

    static func renewedSessionKey(from headers: [AnyHashable: Any], now: Date = Date()) -> (value: String, expiresAt: Date?)? {
        let setCookieValues: [String] = headers.compactMap { k, v in
            guard String(describing: k).caseInsensitiveCompare("Set-Cookie") == .orderedSame else { return nil }
            if let arr = v as? [String] { return arr.joined(separator: ", ") }
            if let arr = v as? [Any] { return arr.map { String(describing: $0) }.joined(separator: ", ") }
            return String(describing: v)
        }
        guard !setCookieValues.isEmpty else { return nil }
        let joined = setCookieValues.joined(separator: ", ")
        if let url = URL(string: "https://claude.ai") {
            let parsed = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": joined], for: url)
            if parsed.contains(where: { $0.name == "sessionKey" }) {
                return sessionCookie(in: parsed, host: "claude.ai", now: now)
            }
        }
        // Fallback when Set-Cookie carries attributes HTTPCookie rejects.
        let matches = allMatches("(?:^|[,\\r\\n])\\s*sessionKey=([^;,\\r\\n]+)", in: joined)
        for m in matches.reversed() where m.count > 1 {
            if let valid = try? ClaudeSessionKey.validate(m[1]) {
                return (valid, nil)
            }
        }
        return nil
    }

    private static func created(_ c: HTTPCookie) -> Double {
        (c.properties?[HTTPCookiePropertyKey("Created")] as? NSNumber)?.doubleValue ?? 0
    }

    private static func isFresher(_ candidate: HTTPCookie, than current: HTTPCookie) -> Bool {
        let cc = created(candidate), curC = created(current)
        if cc != curC { return cc > curC }
        let ce = candidate.expiresDate ?? .distantPast, curE = current.expiresDate ?? .distantPast
        if ce != curE { return ce > curE }
        return candidate.value > current.value
    }
}

struct ClaudeWebFetchResult {
    let usage: ClaudeUsage
    let organizations: [ClaudeOrganization]?
    let organization: ClaudeOrganization?
    let renewedSession: (key: String, expiresAt: Date?)?
}

/// Plan usage: the same numbers as /usage in Claude Code. Needs Claude Code logged in with a Claude subscription.
/// This endpoint isn't a documented public API. Its rate limit is shared per account with every running
/// Claude Code session, which polls it for its own status line, so this client polls gently and backs off on 429.
enum ClaudeUsageClient {
    struct Credential { let token: String; let expiresAt: Date? }

    private static let service = "Claude Code-credentials"
    /// `security` exits with the low byte of the OSStatus: errSecItemNotFound (-25300) → 44.
    private static let itemNotFound: Int32 = 44
    private static let queue = DispatchQueue(label: "ready-room.claude-credential")

    /// The token Claude Code stores in the login Keychain (or ~/.claude/.credentials.json).
    ///
    /// Read through /usr/bin/security, the same way Claude Code reads it. That tool is already trusted on
    /// the item, so there's no prompt. Reading it directly would put Ready Room on the item's partition
    /// list, which knows a self-signed app only by its binary hash, so every rebuild would prompt again.
    static func credential() async -> Result<Credential, ClaudeLinkError> {
        let (status, output) = await withCheckedContinuation { cont in
            queue.async { cont.resume(returning: runSecurity()) }
        }
        var data: Data?
        switch status {
        case 0: data = output
        case itemNotFound, -1:
            let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")
            data = try? Data(contentsOf: file)
        default: return .failure(.denied)
        }
        return parse(data)
    }

    /// `security find-generic-password -s … -w`: exit status and stdout; -1 if it couldn't start.
    private static func runSecurity() -> (Int32, Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service, "-w"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, Data()) }
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, out)
    }

    static func parse(_ data: Data?) -> Result<Credential, ClaudeLinkError> {
        let oauth = dict(dict(parseJSON(data))["claudeAiOauth"])
        guard let tok = str(oauth["accessToken"]), !tok.isEmpty else { return .failure(.noToken) }
        // expiresAt is epoch milliseconds.
        let expires = num(oauth["expiresAt"]).map { Date(timeIntervalSince1970: $0 > 1e12 ? $0 / 1000 : $0) }
        return .success(Credential(token: tok, expiresAt: expires))
    }

    /// Asks for usage with a credential the caller already read, so each refresh reads the Keychain once.
    static func fetch(_ credential: Result<Credential, ClaudeLinkError>) async -> Result<ClaudeUsage, ClaudeLinkError> {
        let cred: Credential
        switch credential {
        case .success(let c): cred = c
        case .failure(let e): return .failure(e)
        }
        // An expired token gets a 429 (not a 401) from this endpoint, so don't spend a request on it.
        if let exp = cred.expiresAt, exp < Date() { return .failure(.expired) }

        guard let url = URL(string: "https://api.anthropic.com/api/oauth/usage") else { return .failure(.offline) }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(cred.token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("ready-room/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        guard let result = try? await URLSession.shared.data(for: req), let http = result.1 as? HTTPURLResponse else {
            return .failure(.offline)
        }
        if http.statusCode == 429 {
            let retry = (http.value(forHTTPHeaderField: "Retry-After")).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return .failure(.rateLimited(retryAfter: retry))
        }
        guard http.statusCode == 200, let root = parseJSON(result.0) as? [String: Any] else { return .failure(.http(http.statusCode)) }
        return .success(parseUsage(root, fetchedAt: Date()))
    }

    /// Reads five_hour, seven_day and extra_usage out of a usage response.
    static func parseUsage(_ root: [String: Any], fetchedAt: Date) -> ClaudeUsage {
        func window(_ key: String) -> UsageWindow? {
            let w = dict(root[key])
            guard let u = num(w["utilization"]) else { return nil }
            return UsageWindow(utilization: u, resetsAt: iso8601(str(w["resets_at"])))
        }
        return ClaudeUsage(session: window("five_hour"), weekly: window("seven_day"),
                           credits: parseCredits(root["extra_usage"]), fetchedAt: fetchedAt)
    }

    /// extra_usage reports cents (used_credits, monthly_limit), so the meter works in dollars.
    /// It's only a meter when the allocation is enabled and capped; a limit of 0 means unlimited.
    static func parseCredits(_ value: Any?) -> UsageCredits? {
        let e = dict(value)
        guard (e["is_enabled"] as? Bool) == true,
              let limit = num(e["monthly_limit"]), limit > 0,
              let used = num(e["used_credits"]) else { return nil }
        return UsageCredits(used: used / 100, limit: limit / 100, utilization: num(e["utilization"]))
    }

    // MARK: Last good reading, kept across restarts

    private static let cacheKey = "claudeUsageCache"

    static func loadCached() -> ClaudeUsage? {
        guard let d = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(ClaudeUsage.self, from: d)
    }

    static func saveCached(_ u: ClaudeUsage) {
        if let d = try? JSONEncoder().encode(u) { UserDefaults.standard.set(d, forKey: cacheKey) }
    }

    // MARK: claude.ai web API

    static let webBase = "https://claude.ai/api"

    private static let webSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()

    static func isCloudflareChallenge(statusCode: Int, headers: [AnyHashable: Any], data: Data) -> Bool {
        guard statusCode == 403 else { return false }
        for (k, v) in headers {
            if String(describing: k).caseInsensitiveCompare("cf-mitigated") == .orderedSame,
               String(describing: v).trimmingCharacters(in: .whitespacesAndNewlines)
                   .caseInsensitiveCompare("challenge") == .orderedSame {
                return true
            }
        }
        guard let prefix = String(bytes: data.prefix(64 * 1024), encoding: .utf8) else { return false }
        return prefix.localizedCaseInsensitiveContains("Just a moment")
    }

    static func webRequest(url: URL, sessionKey: String, cookies: [HTTPCookie]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue(ClaudeCookies.cookieHeader(sessionKey: sessionKey, url: url, jar: cookies), forHTTPHeaderField: "Cookie")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(WebUserAgent.current, forHTTPHeaderField: "User-Agent")
        req.setValue("https://claude.ai", forHTTPHeaderField: "Referer")
        req.setValue("https://claude.ai", forHTTPHeaderField: "Origin")
        return req
    }

    static func parseOverageSpendLimit(_ data: Data) -> UsageCredits? {
        let e = dict(parseJSON(data))
        guard (e["is_enabled"] as? Bool) == true,
              let limit = num(e["monthly_credit_limit"]) ?? num(e["monthly_limit"]), limit > 0,
              let used = num(e["used_credits"]) else { return nil }
        return UsageCredits(used: used / 100, limit: limit / 100, utilization: num(e["utilization"]))
    }

    static func fetchOrganizations(
        sessionKey: String, cookies: [HTTPCookie]
    ) async -> Result<([ClaudeOrganization], (String, Date?)?), ClaudeLinkError> {
        switch await performWebGET(path: "/organizations", sessionKey: sessionKey, cookies: cookies) {
        case .failure(let e):
            return .failure(e)
        case .success(let (data, renewed)):
            guard let orgs = try? JSONDecoder().decode([ClaudeOrganization].self, from: data) else {
                return .failure(.http(200))
            }
            return .success((orgs, renewed))
        }
    }

    static func fetchOrganizationsWithRetry(
        sessionKey: String, cookies: [HTTPCookie], maxAttempts: Int = 3
    ) async -> Result<([ClaudeOrganization], (String, Date?)?), ClaudeLinkError> {
        var attempt = 1
        while true {
            let res = await fetchOrganizations(sessionKey: sessionKey, cookies: cookies)
            switch res {
            case .success:
                return res
            case .failure(.unauthorized) where attempt < maxAttempts:
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                attempt += 1
            case .failure:
                return res
            }
        }
    }

    static func fetchWeb(auth: ClaudeAuth, cookies: [HTTPCookie]) async -> Result<ClaudeWebFetchResult, ClaudeLinkError> {
        guard let raw = auth.sessionKey, let initialKey = try? ClaudeSessionKey.validate(raw) else {
            return .failure(.notSignedIn)
        }
        var currentKey = initialKey
        var renewed: (String, Date?)?
        var orgs: [ClaudeOrganization]?
        var selectedOrg: ClaudeOrganization?
        var orgId: String
        let usedCachedOrg: Bool

        if let saved = auth.organizationId, !saved.isEmpty {
            orgId = saved
            usedCachedOrg = true
        } else {
            usedCachedOrg = false
            switch await fetchOrganizations(sessionKey: currentKey, cookies: cookies) {
            case .failure(let e):
                return .failure(e)
            case .success(let (fetchedOrgs, r)):
                if let r { currentKey = r.0; renewed = r }
                orgs = fetchedOrgs
                guard let picked = ClaudeOrganization.preferred(from: fetchedOrgs, current: nil) else {
                    return .failure(.noOrganization)
                }
                selectedOrg = picked
                orgId = picked.uuid
            }
        }

        let usageResult = await fetchWebUsageWithRecovery(
            orgId: &orgId, usedCachedOrg: usedCachedOrg, currentKey: &currentKey,
            renewed: &renewed, orgs: &orgs, selectedOrg: &selectedOrg, cookies: cookies
        )
        let root: [String: Any]
        switch usageResult {
        case .success(let parsed): root = parsed
        case .failure(let e): return .failure(e)
        }

        var usage = parseUsage(root, fetchedAt: Date())
        if usage.credits == nil,
           let encodedOrg = orgId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           case .success(let (overageData, r)) = await performWebGET(
               path: "/organizations/\(encodedOrg)/overage_spend_limit",
               sessionKey: currentKey, cookies: cookies
           ) {
            if let r { currentKey = r.0; renewed = r }
            if let overageCredits = parseOverageSpendLimit(overageData) {
                usage = ClaudeUsage(session: usage.session, weekly: usage.weekly,
                                    credits: overageCredits, fetchedAt: usage.fetchedAt)
            }
        }

        return .success(ClaudeWebFetchResult(
            usage: usage, organizations: orgs, organization: selectedOrg, renewedSession: renewed
        ))
    }

    private static func fetchWebUsageWithRecovery(
        orgId: inout String,
        usedCachedOrg: Bool,
        currentKey: inout String,
        renewed: inout (String, Date?)?,
        orgs: inout [ClaudeOrganization]?,
        selectedOrg: inout ClaudeOrganization?,
        cookies: [HTTPCookie]
    ) async -> Result<[String: Any], ClaudeLinkError> {
        func requestUsage(for id: String, key: String) async -> Result<([String: Any], (String, Date?)?), ClaudeLinkError> {
            guard let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
                return .failure(.noOrganization)
            }
            switch await performWebGET(path: "/organizations/\(encoded)/usage", sessionKey: key, cookies: cookies) {
            case .failure(let e):
                return .failure(e)
            case .success(let (data, r)):
                guard let root = parseJSON(data) as? [String: Any] else { return .failure(.http(200)) }
                return .success((root, r))
            }
        }

        switch await requestUsage(for: orgId, key: currentKey) {
        case .success(let (root, r)):
            if let r { currentKey = r.0; renewed = r }
            return .success(root)
        case .failure(let err):
            guard usedCachedOrg, err == .unauthorized || err == .http(404) else {
                return .failure(err)
            }
            switch await fetchOrganizations(sessionKey: currentKey, cookies: cookies) {
            case .failure(let orgErr):
                return .failure(orgErr)
            case .success(let (fetchedOrgs, r)):
                if let r { currentKey = r.0; renewed = r }
                orgs = fetchedOrgs
                guard let picked = ClaudeOrganization.preferred(from: fetchedOrgs, current: nil) else {
                    return .failure(.noOrganization)
                }
                guard picked.uuid != orgId else { return .failure(err) }
                selectedOrg = picked
                orgId = picked.uuid
                switch await requestUsage(for: orgId, key: currentKey) {
                case .success(let (root, r2)):
                    if let r2 { currentKey = r2.0; renewed = r2 }
                    return .success(root)
                case .failure(let retryErr):
                    return .failure(retryErr)
                }
            }
        }
    }

    private static func performWebGET(
        path: String, sessionKey: String, cookies: [HTTPCookie]
    ) async -> Result<(Data, (String, Date?)?), ClaudeLinkError> {
        guard let url = URL(string: webBase + path) else { return .failure(.offline) }
        let req = webRequest(url: url, sessionKey: sessionKey, cookies: cookies)
        guard let result = try? await webSession.data(for: req), let http = result.1 as? HTTPURLResponse else {
            return .failure(.offline)
        }
        if http.statusCode == 200 {
            let renewed = ClaudeCookies.renewedSessionKey(from: http.allHeaderFields)
            return .success((result.0, renewed))
        }
        return .failure(webHTTPError(http, data: result.0))
    }

    private static func webHTTPError(_ http: HTTPURLResponse, data: Data) -> ClaudeLinkError {
        if http.statusCode == 429 {
            let retry = http.value(forHTTPHeaderField: "Retry-After")
                .flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return .rateLimited(retryAfter: retry)
        }
        if isCloudflareChallenge(statusCode: http.statusCode, headers: http.allHeaderFields, data: data) {
            return .cloudflareBlocked
        }
        if http.statusCode == 401 || http.statusCode == 403 { return .unauthorized }
        return .http(http.statusCode)
    }
}

/// Safari's compatibility user agent for claude.ai requests.
enum WebUserAgent {
    private static let safariVersion = "27.2"
    static let current = make(safariVersion: safariVersion)

    static func make(safariVersion: String) -> String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/\(safariVersion) Safari/605.1.15"
    }
}
