import Darwin
import Foundation

/// One quota window (5-hour or weekly), as percent used.
struct QuotaWindow {
    let used: Double
    let resetsAt: Date?
    let length: TimeInterval?
}

struct QuotaGroup {
    let name: String
    var session: QuotaWindow?
    var weekly: QuotaWindow?
}

struct AntigravityUsage {
    let groups: [QuotaGroup]
    let fetchedAt: Date
}

enum AntigravityError: Error {
    case notRunning   // no Antigravity language server found
    case noResponse   // found one, but it didn't answer a quota request
}

/// Reads Antigravity's quota from its own local language server, the way the Antigravity UI does.
/// Nothing leaves the Mac: the server listens on 127.0.0.1 and is only there while Antigravity is running.
/// This is an internal interface, so a future Antigravity update can change it.
enum AntigravityClient {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        return URLSession(configuration: c, delegate: LoopbackTrust(), delegateQueue: nil)
    }()

    struct Server { let pid: String; let csrf: String; let httpPort: Int?; let httpCsrf: String? }

    static func fetch() async -> Result<AntigravityUsage, AntigravityError> {
        // Antigravity 2.35+ hands its language server the token over stdin, but records the token and
        // ports in ~/.gemini/antigravity/daemon/*.json. Older builds put --csrf_token on the command line.
        let descriptors = daemonDescriptors()
        for d in descriptors {
            // Plain HTTP first: it's loopback-only and avoids TLS trouble with the server's self-signed certificate.
            var bases: [String] = []
            if let hp = d.httpPort { bases.append("http://127.0.0.1:\(hp)") }
            if let hs = d.httpsPort { bases.append("https://127.0.0.1:\(hs)") }
            for base in bases {
                if let r = await post(base, "RetrieveUserQuotaSummary", token: d.token), let u = parseSummary(r) { return .success(u) }
                if let r = await post(base, "GetUserStatus", token: d.token), let u = parseStatus(r) { return .success(u) }
            }
        }
        let found = servers()
        guard !found.isEmpty || !descriptors.isEmpty else { return .failure(.notRunning) }
        for s in found {
            var bases = ports(pid: s.pid).map { ("https://127.0.0.1:\($0)", s.csrf) }
            if let hp = s.httpPort { bases.append(("http://127.0.0.1:\(hp)", s.httpCsrf ?? s.csrf)) }
            for (base, token) in bases {
                if let r = await post(base, "RetrieveUserQuotaSummary", token: token), let u = parseSummary(r) { return .success(u) }
                if let r = await post(base, "GetUserStatus", token: token), let u = parseStatus(r) { return .success(u) }
            }
        }
        return .failure(.noResponse)
    }

    // MARK: Discovery

    struct Descriptor { let token: String; let httpPort: Int?; let httpsPort: Int? }

    /// ~/.gemini/antigravity*/daemon/{hub,ls}_*.json, for language servers that are still running.
    static func daemonDescriptors() -> [Descriptor] {
        let fm = FileManager.default
        let gemini = fm.homeDirectoryForCurrentUser.appendingPathComponent(".gemini", isDirectory: true)
        let roots = ((try? fm.contentsOfDirectory(atPath: gemini.path)) ?? []).filter { $0.hasPrefix("antigravity") }
        var out: [Descriptor] = []
        for root in roots {
            let dir = gemini.appendingPathComponent(root).appendingPathComponent("daemon", isDirectory: true)
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasSuffix(".json") {
                let d = dict(parseJSON(try? Data(contentsOf: dir.appendingPathComponent(name))))
                guard let token = str(d["csrfToken"]), !token.isEmpty else { continue }
                if let pid = num(d["pid"]), kill(pid_t(pid), 0) != 0 { continue } // stale file from a quit session
                let http = num(d["httpPort"]).map { Int($0) }, https = num(d["httpsPort"]).map { Int($0) }
                guard http != nil || https != nil else { continue }
                out.append(Descriptor(token: token, httpPort: http, httpsPort: https))
            }
        }
        return out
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

    private static func post(_ base: String, _ method: String, token: String) async -> [String: Any]? {
        guard let url = URL(string: "\(base)/exa.language_server_pb.LanguageServerService/\(method)") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        req.setValue(token, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        let body: [String: Any] = ["metadata": ["ideName": "antigravity", "extensionName": "antigravity", "locale": "en", "ideVersion": "unknown"]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let result = try? await session.data(for: req),
              let http = result.1 as? HTTPURLResponse, http.statusCode == 200 else { return nil }
        return parseJSON(result.0) as? [String: Any]
    }

    // MARK: Parsing

    /// RetrieveUserQuotaSummary: groups ("Gemini Models", "Claude and GPT models") with 5-hour and weekly buckets.
    static func parseSummary(_ root: [String: Any]) -> AntigravityUsage? {
        let resp = root["response"] != nil ? dict(root["response"]) : root
        var groups: [QuotaGroup] = []
        for g in arr(resp["groups"]).map({ dict($0) }) {
            var group = QuotaGroup(name: shortName(str(g["displayName"]) ?? "Models"))
            for b in arr(g["buckets"]).map({ dict($0) }) {
                guard let remaining = num(dict(b["remaining"])["remainingFraction"]) ?? num(b["remainingFraction"]) else { continue }
                let tag = [str(b["bucketId"]), str(b["displayName"]), str(b["window"]), str(b["description"])]
                    .compactMap { $0 }.joined(separator: " ").lowercased()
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
        return groups.isEmpty ? nil : AntigravityUsage(groups: groups, fetchedAt: Date())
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
