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

enum ClaudeLinkError: Error {
    case noToken                         // Claude Code isn't logged in with a Claude plan
    case denied                          // the person declined the Keychain prompt
    case expired                         // Claude Code's token lapsed; Claude Code renews it when next used
    case rateLimited(retryAfter: TimeInterval?)
    case http(Int)
    case offline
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
}
