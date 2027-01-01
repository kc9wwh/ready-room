import Darwin
import Foundation

/// One quota window (5-hour or weekly), as percent used.
struct QuotaWindow: Codable, Equatable {
    let used: Double
    let resetsAt: Date?
    let length: TimeInterval?
}

struct QuotaGroup: Codable, Equatable {
    let name: String
    var session: QuotaWindow?
    var weekly: QuotaWindow?
}

struct AntigravityUsage: Codable, Equatable {
    let groups: [QuotaGroup]
    let fetchedAt: Date
}

enum AntigravityError: Error, Equatable {
    case notRunning   // no Antigravity language server or CLI found
    case noResponse   // found one, but it didn't answer a quota request
}

/// Reads Antigravity's quota from its local language server (including T3 Code's ACP server),
/// falling back to `agy usage --json` when no daemon answers.
/// This is an internal interface, so a future Antigravity update can change it.
enum AntigravityClient {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        return URLSession(configuration: c, delegate: LoopbackTrust(), delegateQueue: nil)
    }()

    private static let cacheKey = "antigravityUsageCache"
    private static let statusBody: [String: Any] = [
        "metadata": ["ideName": "antigravity", "extensionName": "antigravity", "locale": "en", "ideVersion": "unknown"]
    ]
    private static let shellLock = NSLock()
    private static var shellLookupDone = false
    private static var shellLookupValue: String?

    struct Server { let pid: String; let csrf: String; let httpPort: Int?; let httpCsrf: String? }
    struct Descriptor: Equatable { let token: String; let httpPort: Int?; let httpsPort: Int? }

    // MARK: Last good reading, kept across restarts

    static func loadCached(defaults: UserDefaults = .standard) -> AntigravityUsage? {
        guard let d = defaults.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(AntigravityUsage.self, from: d)
    }

    static func saveCached(_ u: AntigravityUsage, defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(u) { defaults.set(d, forKey: cacheKey) }
    }

    static func fetch() async -> Result<AntigravityUsage, AntigravityError> {
        await fetch(
            descriptors: daemonDescriptors(),
            legacyServers: { servers() },
            cliPath: { resolveCLI() },
            post: { base, method, token, body in await post(base, method, token: token, body: body) },
            ports: { pid in ports(pid: pid) },
            runCLI: { path in await runAsync(path, ["usage", "--json"]) }
        )
    }

    static func fetch(
        descriptors: [Descriptor],
        legacyServers: () -> [Server],
        cliPath: () -> String?,
        post: (String, String, String, [String: Any]) async -> [String: Any]?,
        ports: (String) -> [Int],
        runCLI: (String) async -> Data?
    ) async -> Result<AntigravityUsage, AntigravityError> {
        // Antigravity 2.35+ hands its language server the token over stdin, but records the token and
        // ports in daemon/*.json. Older builds put --csrf_token on the command line.
        for d in descriptors {
            // Plain HTTP first: it's loopback-only and avoids TLS trouble with the server's self-signed certificate.
            var bases: [String] = []
            if let hp = d.httpPort, hp > 0 { bases.append("http://127.0.0.1:\(hp)") }
            if let hs = d.httpsPort, hs > 0 { bases.append("https://127.0.0.1:\(hs)") }
            for base in bases {
                if let r = await post(base, "RetrieveUserQuotaSummary", d.token, [:]), let u = parseSummary(r) { return .success(u) }
                if let r = await post(base, "GetUserStatus", d.token, statusBody), let u = parseStatus(r) { return .success(u) }
            }
        }
        let found = legacyServers()
        for s in found {
            var bases = ports(s.pid).map { ("https://127.0.0.1:\($0)", s.csrf) }
            if let hp = s.httpPort, hp > 0 { bases.append(("http://127.0.0.1:\(hp)", s.httpCsrf ?? s.csrf)) }
            for (base, token) in bases {
                if let r = await post(base, "RetrieveUserQuotaSummary", token, [:]), let u = parseSummary(r) { return .success(u) }
                if let r = await post(base, "GetUserStatus", token, statusBody), let u = parseStatus(r) { return .success(u) }
            }
        }
        let cli = cliPath()
        if let cli, let data = await runCLI(cli),
           let root = parseJSON(data) as? [String: Any],
           let u = parseCLIUsage(root) {
            return .success(u)
        }
        guard !descriptors.isEmpty || !found.isEmpty || cli != nil else { return .failure(.notRunning) }
        return .failure(.noResponse)
    }

    // MARK: Discovery

    /// ~/.gemini/antigravity*/daemon/*.json and T3 Code's ACP daemon/*.json files, newest first.
    static func daemonDescriptors(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isAlive: (pid_t) -> Bool = { pid in kill(pid, 0) == 0 || errno == EPERM }
    ) -> [Descriptor] {
        let fm = FileManager.default
        var daemonDirs: [URL] = []

        let gemini = home.appendingPathComponent(".gemini", isDirectory: true)
        for root in (try? fm.contentsOfDirectory(atPath: gemini.path)) ?? [] where root.hasPrefix("antigravity") {
            daemonDirs.append(gemini.appendingPathComponent(root).appendingPathComponent("daemon", isDirectory: true))
        }

        let t3Providers = home.appendingPathComponent(".t3/userdata/providers/antigravity", isDirectory: true)
        for provider in (try? fm.contentsOfDirectory(atPath: t3Providers.path)) ?? [] {
            let providerDir = t3Providers.appendingPathComponent(provider, isDirectory: true)
            for sub in (try? fm.contentsOfDirectory(atPath: providerDir.path)) ?? [] where sub.hasPrefix("antigravity") {
                daemonDirs.append(providerDir.appendingPathComponent(sub).appendingPathComponent("daemon", isDirectory: true))
            }
        }

        var files: [(url: URL, mtime: Date)] = []
        for dir in daemonDirs {
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasSuffix(".json") {
                let url = dir.appendingPathComponent(name)
                let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                files.append((url: url, mtime: mtime))
            }
        }
        files.sort {
            if $0.mtime != $1.mtime { return $0.mtime > $1.mtime }
            return $0.url.path < $1.url.path
        }

        var out: [Descriptor] = []
        for entry in files {
            let d = dict(parseJSON(try? Data(contentsOf: entry.url)))
            guard let token = str(d["csrfToken"]), !token.isEmpty else { continue }
            if let pid = num(d["pid"]) {
                guard pid > 0, pid <= Double(Int32.max), isAlive(pid_t(pid)) else { continue } // stale or invalid pid
            }
            let http = num(d["httpPort"]).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            let https = num(d["httpsPort"]).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            guard http != nil || https != nil else { continue }
            let desc = Descriptor(token: token, httpPort: http, httpsPort: https)
            if !out.contains(desc) { out.append(desc) }
        }
        return out
    }

    static func resolveCLI(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        loginShell: () -> String? = cachedLoginShellAgy
    ) -> String? {
        let candidates = [
            home.appendingPathComponent(".local/bin/agy").path,
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
        ]
        for path in candidates where isExecutable(path) { return path }
        let found = (loginShell() ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("/") }
        guard let found, isExecutable(found) else { return nil }
        return found
    }

    private static func cachedLoginShellAgy() -> String? {
        shellLock.lock()
        defer { shellLock.unlock() }
        if shellLookupDone { return shellLookupValue }
        shellLookupDone = true
        shellLookupValue = loginShellLookup()
        return shellLookupValue
    }

    private static func loginShellLookup() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "command -v agy"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning { p.terminate(); return nil }
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    private static func runAsync(_ path: String, _ args: [String], timeout: TimeInterval = 10) async -> Data? {
        await withCheckedContinuation { cont in
            let queue = DispatchQueue.global(qos: .utility)
            let lock = NSLock()
            var finished = false
            let p = Process()
            let pipe = Pipe()
            var timeoutItem: DispatchWorkItem?

            func finish(_ data: Data?) {
                lock.lock()
                guard !finished else { lock.unlock(); return }
                finished = true
                let item = timeoutItem
                timeoutItem = nil
                lock.unlock()
                item?.cancel()
                cont.resume(returning: data)
            }

            let item = DispatchWorkItem {
                if p.isRunning { p.terminate() }
                finish(nil)
            }
            lock.lock()
            timeoutItem = item
            lock.unlock()
            queue.asyncAfter(deadline: .now() + timeout, execute: item)

            queue.async {
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { finish(nil); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                finish(p.terminationStatus == 0 ? data : nil)
            }
        }
    }

    static func servers() -> [Server] {
        run("/bin/ps", ["-ax", "-o", "pid=,command="]).split(separator: "\n").compactMap { raw in
            let line = String(raw)
            let lower = line.lowercased()
            guard lower.contains("language_server") || lower.contains("language-server"), lower.contains("antigravity") else { return nil }
            let pid = String(line.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber })
            guard !pid.isEmpty, let csrf = flag("csrf_token", in: line) else { return nil }
            return Server(pid: pid, csrf: csrf,
                          httpPort: flag("extension_server_port", in: line).flatMap { Int($0) },
                          httpCsrf: flag("extension_server_csrf_token", in: line))
        }
    }

    private static func flag(_ name: String, in line: String) -> String? {
        firstMatch("--\(name)[=\\s]+([^\\s\"']+)", in: line)
    }

    static func ports(pid: String) -> [Int] {
        let out = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-p", pid])
        var seen: [Int] = []
        for m in allMatches(":(\\d+) \\(LISTEN\\)", in: out) {
            if let p = Int(m[1]), !seen.contains(p) { seen.append(p) }
        }
        return seen
    }

    private static func run(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: Requests

    private static func post(_ base: String, _ method: String, token: String, body: [String: Any]) async -> [String: Any]? {
        guard let url = URL(string: "\(base)/exa.language_server_pb.LanguageServerService/\(method)") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        req.setValue(token, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let result = try? await session.data(for: req),
              let http = result.1 as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return parseJSON(result.0) as? [String: Any]
    }

    // MARK: Parsing

    /// `agy usage --json`: command.data.groups with remaining_fraction and reset_time.
    static func parseCLIUsage(_ root: [String: Any], now: Date = Date()) -> AntigravityUsage? {
        if let status = str(root["status"]), status.uppercased() != "SUCCESS" { return nil }
        let rawGroups = arr(dict(dict(root["command"])["data"])["groups"])
        return parseGroups(rawGroups, now: now)
    }

    /// RetrieveUserQuotaSummary: groups ("Gemini Models", "Claude and GPT models") with 5-hour and weekly buckets.
    static func parseSummary(_ root: [String: Any], now: Date = Date()) -> AntigravityUsage? {
        let resp = root["response"] != nil ? dict(root["response"]) : root
        return parseGroups(arr(resp["groups"]), now: now)
    }

    private static func parseGroups(_ rawGroups: [Any], now: Date) -> AntigravityUsage? {
        var groups: [QuotaGroup] = []
        for g in rawGroups.map({ dict($0) }) {
            var group = QuotaGroup(name: shortName(str(g["displayName"]) ?? str(g["name"]) ?? "Models"))
            for b in arr(g["buckets"]).map({ dict($0) }) {
                guard let remaining = num(dict(b["remaining"])["remainingFraction"])
                    ?? num(b["remainingFraction"])
                    ?? num(b["remaining_fraction"]) else { continue }
                let explicitWindow = str(b["window"])?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let tag: String
                if !explicitWindow.isEmpty {
                    tag = explicitWindow
                } else {
                    tag = [str(b["bucketId"]), str(b["id"]), str(b["displayName"]), str(b["name"]), str(b["window"]), str(b["description"])]
                        .compactMap { $0 }.joined(separator: " ").lowercased()
                }
                let weekly = tag.contains("week") || tag.contains("7d") || tag.contains("7-day")
                let sessionish = tag.contains("5h") || tag.contains("5-hour") || tag.contains("five") || tag.contains("session") || tag.contains("hour")
                let w = QuotaWindow(used: max(0, min(100, (1 - remaining) * 100)), resetsAt: findReset(b),
                                    length: weekly ? 7 * 86_400 : (sessionish ? 5 * 3600 : nil))
                // Each slot keeps its most-used candidate, so a tight model-specific bucket isn't hidden.
                if weekly {
                    if (group.weekly?.used ?? -1) < w.used { group.weekly = w }
                } else if (group.session?.used ?? -1) < w.used {
                    group.session = w
                }
            }
            if group.session != nil || group.weekly != nil { groups.append(group) }
        }
        return groups.isEmpty ? nil : AntigravityUsage(groups: groups, fetchedAt: now)
    }

    /// GetUserStatus (older builds): one quota per model. Shows the two most-used models.
    static func parseStatus(_ root: [String: Any]) -> AntigravityUsage? {
        let configs = arr(dict(dict(root["userStatus"])["cascadeModelConfigData"])["clientModelConfigs"]).map { dict($0) }
        let windows: [(String, QuotaWindow)] = configs.compactMap { c in
            let q = dict(c["quotaInfo"])
            guard let remaining = num(q["remainingFraction"]) else { return nil }
            return (shortName(str(c["label"]) ?? "Model"),
                    QuotaWindow(used: max(0, min(100, (1 - remaining) * 100)), resetsAt: findReset(q), length: nil))
        }
        let top = windows.sorted { $0.1.used > $1.1.used }.prefix(2)
        guard !top.isEmpty else { return nil }
        return AntigravityUsage(groups: top.map { QuotaGroup(name: $0.0, session: $0.1, weekly: nil) }, fetchedAt: Date())
    }

    /// "Claude and GPT models" → "CLAUDE+GPT"; "Gemini Models" → "GEMINI".
    static func shortName(_ s: String) -> String {
        s.replacingOccurrences(of: " models", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " and ", with: "+", options: .caseInsensitive)
            .uppercased()
    }

    /// The first reset time anywhere in a bucket: ISO-8601, epoch seconds/ms, or a protobuf Timestamp.
    static func findReset(_ any: Any?) -> Date? {
        if let d = any as? [String: Any] {
            for (k, v) in d where k.lowercased().contains("reset") {
                if let s = v as? String, let date = iso8601(s) { return date }
                if let n = num(v), n > 1e9 { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
                if let secs = num(dict(v)["seconds"]) { return Date(timeIntervalSince1970: secs) }
            }
            for v in d.values { if let r = findReset(v) { return r } }
        } else if let a = any as? [Any] {
            for v in a { if let r = findReset(v) { return r } }
        }
        return nil
    }
}

/// Accepts the self-signed certificate of a server on this Mac's loopback address, and nothing else.
final class LoopbackTrust: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        if space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           space.host == "127.0.0.1" || space.host == "localhost",
           let trust = space.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
