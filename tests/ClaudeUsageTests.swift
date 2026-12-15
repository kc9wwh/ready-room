import Foundation

let claudeUsageTests: [(String, () throws -> Void)] = [
    ("testClaudeUsageParsesWindows", testClaudeUsageParsesWindows),
    ("testClaudeUsageCreditsWhenEnabled", testClaudeUsageCreditsWhenEnabled),
    ("testClaudeUsageCreditsMissingOrDisabled", testClaudeUsageCreditsMissingOrDisabled),
    ("testClaudeUsageCreditsAreCents", testClaudeUsageCreditsAreCents),
    ("testClaudeUsageDecodesCacheWithoutCredits", testClaudeUsageDecodesCacheWithoutCredits),
    ("testClaudeSourceConfigParsing", testClaudeSourceConfigParsing),
    ("testClaudeConfigSetSourceInPlace", testClaudeConfigSetSourceInPlace),
    ("testClaudeUsageOverageSpendLimitParsing", testClaudeUsageOverageSpendLimitParsing),
    ("testClaudeOrganizationSelection", testClaudeOrganizationSelection),
    ("testClaudeSessionKeyValidation", testClaudeSessionKeyValidation),
    ("testClaudeClearanceCookieFiltering", testClaudeClearanceCookieFiltering),
    ("testClaudeSessionCookieExtractionAndRenewal", testClaudeSessionCookieExtractionAndRenewal),
    ("testClaudeCloudflareDetection", testClaudeCloudflareDetection),
    ("testClaudeAuthStoreRoundTripAndPermissions", testClaudeAuthStoreRoundTripAndPermissions),
    ("testWebUserAgent", testWebUserAgent),
]

private func approx(_ a: Double?, _ b: Double) -> Bool {
    guard let a else { return false }
    return abs(a - b) < 0.0001
}

func testClaudeUsageParsesWindows() {
    let at = Date(timeIntervalSince1970: 1_000)
    let u = ClaudeUsageClient.parseUsage([
        "five_hour": ["utilization": 43.0, "resets_at": "2026-12-08T18:00:00Z"],
        "seven_day": ["utilization": 57.0, "resets_at": "2026-12-12T18:00:00.500Z"],
    ], fetchedAt: at)
    check(approx(u.session?.utilization, 43) && approx(u.weekly?.utilization, 57), "windows \(u)")
    check(u.session?.resetsAt != nil && u.weekly?.resetsAt != nil, "reset times \(u)")
    check(u.credits == nil, "credits without extra_usage")
    check(u.fetchedAt == at, "fetchedAt")
}

func testClaudeUsageCreditsWhenEnabled() {
    let u = ClaudeUsageClient.parseUsage(["extra_usage": [
        "is_enabled": true, "monthly_limit": 20_000, "used_credits": 2_655, "utilization": 13.275,
    ]], fetchedAt: Date())
    check(approx(u.credits?.used, 26.55) && approx(u.credits?.limit, 200), "dollars \(String(describing: u.credits))")
    check(approx(u.credits?.percent, 13.275), "percent \(String(describing: u.credits?.percent))")
}

func testClaudeUsageCreditsMissingOrDisabled() {
    check(ClaudeUsageClient.parseCredits(nil) == nil, "missing")
    check(ClaudeUsageClient.parseCredits(["is_enabled": false, "monthly_limit": 20_000, "used_credits": 2_655]) == nil,
          "disabled")
    check(ClaudeUsageClient.parseCredits(["is_enabled": true, "monthly_limit": 0, "used_credits": 1]) == nil,
          "a limit of 0 means unlimited")
}

func testClaudeUsageCreditsAreCents() {
    let c = ClaudeUsageClient.parseCredits(["is_enabled": true, "monthly_limit": 10_000, "used_credits": 500])
    check(approx(c?.used, 5) && approx(c?.limit, 100), "cents become dollars \(String(describing: c))")
    check(c?.utilization == nil, "utilization absent")
    check(approx(c?.percent, 5), "percent falls back to spend \(String(describing: c?.percent))")
}

func testClaudeUsageDecodesCacheWithoutCredits() throws {
    // A claudeUsageCache entry written before credits existed: no `credits` key at all.
    let old = Data(#"{"session":{"utilization":43},"weekly":{"utilization":57},"fetchedAt":0}"#.utf8)
    let u = try JSONDecoder().decode(ClaudeUsage.self, from: old)
    check(u.credits == nil && approx(u.session?.utilization, 43) && approx(u.weekly?.utilization, 57), "old cache \(u)")

    let with = ClaudeUsage(session: nil, weekly: nil,
                           credits: UsageCredits(used: 26.55, limit: 200, utilization: nil), fetchedAt: Date())
    let back = try JSONDecoder().decode(ClaudeUsage.self, from: JSONEncoder().encode(with))
    check(back.credits == with.credits, "round trip \(String(describing: back.credits))")
}

private func makeCookie(
    _ name: String,
    domain: String = ".claude.ai",
    value: String = "v",
    expires: Date? = Date().addingTimeInterval(3600),
    created: Double? = nil
) -> HTTPCookie {
    var props: [HTTPCookiePropertyKey: Any] = [
        .name: name, .value: value, .domain: domain, .path: "/", .secure: "TRUE",
    ]
    if let expires { props[.expires] = expires }
    if let created { props[HTTPCookiePropertyKey("Created")] = created }
    return HTTPCookie(properties: props)!
}

func testClaudeSourceConfigParsing() {
    check(ClaudeSource(config: "web") == .web, "web")
    check(ClaudeSource(config: "oauth") == .oauth, "oauth")
    check(ClaudeSource(config: " OAUTH\n") == .oauth, "trimmed upper")
    check(ClaudeSource(config: " WEB ") == .web, "trimmed web")
    check(ClaudeSource(config: nil) == .web, "nil defaults to web")
    check(ClaudeSource(config: "bogus") == .web, "invalid defaults to web")
    check(ClaudeSource(config: 7) == .web, "non-string defaults to web")
    check(ClaudeSource.web.literal == "\"web\"", "web literal")
    check(ClaudeSource.oauth.literal == "\"oauth\"", "oauth literal")
}

func testClaudeConfigSetSourceInPlace() {
    let existing = "{\n  \"theme\": \"titan\",\n  \"claude\": { \"enabled\": true, \"source\": \"web\", \"refreshMinutes\": 10 }\n}\n"
    let replaced = AppConfig.settingClaudeSource(.oauth, in: existing)
    check(replaced == "{\n  \"theme\": \"titan\",\n  \"claude\": { \"enabled\": true, \"source\": \"oauth\", \"refreshMinutes\": 10 }\n}\n",
          "replace existing source: \(replaced)")

    let noSource = "{\n  \"theme\": \"titan\",\n  \"claude\": {\n    \"enabled\": true,\n    \"refreshMinutes\": 10\n  }\n}\n"
    let insertedInClaude = AppConfig.settingClaudeSource(.web, in: noSource)
    check(insertedInClaude == "{\n  \"theme\": \"titan\",\n  \"claude\": {\n    \"source\": \"web\",\n    \"enabled\": true,\n    \"refreshMinutes\": 10\n  }\n}\n",
          "insert into multiline claude block: \(insertedInClaude)")

    let noClaude = "{\n  \"theme\": \"titan\"\n}\n"
    let insertedBlock = AppConfig.settingClaudeSource(.oauth, in: noClaude)
    check(insertedBlock.contains("\"claude\": { \"source\": \"oauth\" }"), "insert claude block: \(insertedBlock)")
    check(insertedBlock.contains("\"theme\": \"titan\""), "keeps existing key: \(insertedBlock)")

    let bom = "\u{FEFF}"
    let withBOM = bom + "{\n  \"claude\": {\n    \"enabled\": true\n  }\n}\n"
    let outBOM = AppConfig.settingClaudeSource(.oauth, in: withBOM)
    check(outBOM.hasPrefix(bom), "preserves BOM")
    check(outBOM.contains("\"source\": \"oauth\""), "inserts with BOM: \(outBOM)")
}

func testClaudeUsageOverageSpendLimitParsing() {
    let enabled = Data(#"{"is_enabled":true,"monthly_credit_limit":20000,"used_credits":6392,"currency":"usd"}"#.utf8)
    let credits = ClaudeUsageClient.parseOverageSpendLimit(enabled)
    check(approx(credits?.used, 63.92) && approx(credits?.limit, 200), "overage dollars \(String(describing: credits))")
    check(approx(credits?.percent, 31.96), "overage percent \(String(describing: credits?.percent))")

    let disabled = Data(#"{"is_enabled":false,"monthly_credit_limit":20000,"used_credits":6392}"#.utf8)
    check(ClaudeUsageClient.parseOverageSpendLimit(disabled) == nil, "disabled")

    let zeroLimit = Data(#"{"is_enabled":true,"monthly_credit_limit":0,"used_credits":100}"#.utf8)
    check(ClaudeUsageClient.parseOverageSpendLimit(zeroLimit) == nil, "zero limit")

    let missingEnabled = Data(#"{"monthly_credit_limit":20000,"used_credits":100}"#.utf8)
    check(ClaudeUsageClient.parseOverageSpendLimit(missingEnabled) == nil, "missing is_enabled")
}

func testClaudeOrganizationSelection() {
    let apiOnly = ClaudeOrganization(uuid: "org-api", name: "Console", capabilities: ["api"])
    let chatOne = ClaudeOrganization(uuid: "org-chat", name: "Personal", capabilities: ["chat"])
    let chatTwo = ClaudeOrganization(uuid: "org-team", name: "Team", capabilities: ["chat", "claude_max"])

    check(ClaudeOrganization.preferred(from: [apiOnly, chatOne, chatTwo], current: "org-team")?.uuid == "org-team",
          "keeps valid current")
    check(ClaudeOrganization.preferred(from: [apiOnly, chatOne, chatTwo], current: "org-stale")?.uuid == "org-chat",
          "drops stale current and prefers chat")
    check(ClaudeOrganization.preferred(from: [apiOnly, chatOne], current: nil)?.uuid == "org-chat",
          "skips API-only orgs")
    check(ClaudeOrganization.preferred(from: [apiOnly], current: nil)?.uuid == "org-api",
          "falls back to first org when none has chat")
    check(ClaudeOrganization.preferred(from: [], current: nil) == nil, "empty returns nil")
}

func testClaudeSessionKeyValidation() throws {
    let clean = try ClaudeSessionKey.validate("  sk-ant-sid01-abcdef_1234567890  \n")
    check(clean == "sk-ant-sid01-abcdef_1234567890", "trims whitespace: \(clean)")

    let invalidInputs = [
        "",
        "   \n",
        "not-a-key-1234567890-abcdef",
        "sk-ant-short-1",
        "sk-ant-sid01-has space-123456",
        "sk-ant-sid01-ctrl\0char-123456",
        "sk-ant-sid01-bad$char-123456",
        "sk-ant-noseparatorafterprefix12345",
    ]
    for bad in invalidInputs {
        var threw = false
        do { _ = try ClaudeSessionKey.validate(bad) } catch { threw = true }
        check(threw, "expected rejection for '\(bad)'")
    }
}

func testClaudeClearanceCookieFiltering() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let future = now.addingTimeInterval(3600)
    let past = now.addingTimeInterval(-60)

    let jar = [
        makeCookie("__cf_bm", domain: ".claude.ai", value: "bm1", expires: future, created: 100),
        makeCookie("anthropic-device-id", domain: "claude.ai", value: "dev1", expires: future, created: 100),
        makeCookie("sessionKey", domain: ".claude.ai", value: "sk-ant-sid01-should-not-leak-123456", expires: future, created: 100),
        makeCookie("cf_clearance", domain: ".claude.ai", value: "cf-old", expires: now.addingTimeInterval(7200), created: 100),
        makeCookie("cf_clearance", domain: ".claude.ai", value: "cf-new", expires: future, created: 200),
        makeCookie("cf_clearance", domain: ".notclaude.ai", value: "foreign1", expires: future, created: 300),
        makeCookie("cf_clearance", domain: "evil-claude.ai", value: "foreign2", expires: future, created: 300),
        makeCookie("__cf_bm", domain: ".claude.ai", value: "expired", expires: past, created: 999),
    ]
    let clearance = ClaudeCookies.clearanceCookies(host: "claude.ai", in: jar, now: now)
    check(clearance.map(\.name) == ["__cf_bm", "anthropic-device-id", "cf_clearance"], "names \(clearance.map(\.name))")
    check(clearance.last?.value == "cf-new", "newest Created wins: \(String(describing: clearance.last?.value))")

    let tieJar = [
        makeCookie("cf_clearance", value: "shorter", expires: now.addingTimeInterval(100), created: 50),
        makeCookie("cf_clearance", value: "longer", expires: now.addingTimeInterval(200), created: 50),
    ]
    check(ClaudeCookies.clearanceCookies(host: "claude.ai", in: tieJar, now: now).first?.value == "longer",
          "later expiry breaks Created tie")

    let domainJar = [makeCookie("cf_clearance", domain: ".claude.ai", expires: future)]
    let hostJar = [makeCookie("cf_clearance", domain: "claude.ai", expires: future)]
    check(ClaudeCookies.clearanceCookies(host: "api.claude.ai", in: domainJar, now: now).count == 1, "domain matches subdomain")
    check(ClaudeCookies.clearanceCookies(host: "api.claude.ai", in: hostJar, now: now).isEmpty, "host-only skips subdomain")

    let header = ClaudeCookies.cookieHeader(
        sessionKey: "sk-ant-sid01-test-key-123456",
        url: URL(string: "https://claude.ai/api/organizations")!,
        jar: jar,
        now: now
    )
    check(header == "sessionKey=sk-ant-sid01-test-key-123456; __cf_bm=bm1; anthropic-device-id=dev1; cf_clearance=cf-new",
          "cookie header: \(header)")
}

func testClaudeSessionCookieExtractionAndRenewal() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let future = now.addingTimeInterval(3600)
    let past = now.addingTimeInterval(-60)

    let jar = [
        makeCookie("sessionKey", domain: ".notclaude.ai", value: "sk-ant-sid01-foreign-key-123456", expires: future, created: 500),
        makeCookie("sessionKey", domain: ".claude.ai", value: "sk-ant-sid01-expired-key-123456", expires: past, created: 400),
        makeCookie("sessionKey", domain: ".claude.ai", value: "bad-format", expires: future, created: 400),
        makeCookie("sessionKey", domain: ".claude.ai", value: "sk-ant-sid01-valid-older-123456", expires: future, created: 100),
        makeCookie("sessionKey", domain: ".claude.ai", value: "sk-ant-sid01-valid-newer-123456", expires: future, created: 200),
    ]
    let picked = ClaudeCookies.sessionCookie(in: jar, host: "claude.ai", now: now)
    check(picked?.value == "sk-ant-sid01-valid-newer-123456", "picked freshest valid key: \(String(describing: picked))")

    let joinedHeader = "__cf_bm=abc123; Path=/; HttpOnly, sessionKey=sk-ant-sid01-renewed-key-123456; Path=/; Expires=Wed, 12 Jan 2028 00:00:00 GMT; HttpOnly; Secure"
    let renewed = ClaudeCookies.renewedSessionKey(from: ["Set-Cookie": joinedHeader], now: now)
    check(renewed?.value == "sk-ant-sid01-renewed-key-123456", "renewed key: \(String(describing: renewed))")
    check(renewed?.expiresAt != nil, "renewed expiry parsed")

    let ignored = ClaudeCookies.renewedSessionKey(from: ["Set-Cookie": "__cf_bm=abc; Path=/, sessionKey=invalid; Path=/"], now: now)
    check(ignored == nil, "ignores invalid renewed key")

    let expiredSetCookie = "sessionKey=sk-ant-sid01-expired-key-123456; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT; HttpOnly; Secure"
    check(ClaudeCookies.renewedSessionKey(from: ["Set-Cookie": expiredSetCookie], now: now) == nil,
          "ignores expired Set-Cookie sessionKey")
}

func testClaudeCloudflareDetection() {
    check(ClaudeUsageClient.isCloudflareChallenge(statusCode: 403, headers: ["CF-Mitigated": "challenge"], data: Data()),
          "cf-mitigated header")
    check(ClaudeUsageClient.isCloudflareChallenge(statusCode: 403, headers: [:], data: Data("<html><title>Just a moment...</title></html>".utf8)),
          "Just a moment body")
    check(!ClaudeUsageClient.isCloudflareChallenge(statusCode: 403, headers: [:], data: Data(#"{"error":{"type":"permission_error"}}"#.utf8)),
          "JSON 403 is not Cloudflare")
    check(!ClaudeUsageClient.isCloudflareChallenge(statusCode: 401, headers: ["cf-mitigated": "challenge"], data: Data("Just a moment".utf8)),
          "401 is not Cloudflare")
    check(!ClaudeUsageClient.isCloudflareChallenge(statusCode: 200, headers: [:], data: Data("Just a moment".utf8)),
          "200 is not Cloudflare")
}

func testClaudeAuthStoreRoundTripAndPermissions() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("claude-auth-\(UUID().uuidString)", isDirectory: true)
    let file = dir.appendingPathComponent("claude.json")
    defer { try? FileManager.default.removeItem(at: dir) }

    let missing = ClaudeAuthStore.load(url: file)
    check(!missing.isSignedIn && !missing.signedOut, "missing defaults")

    let exp = Date(timeIntervalSince1970: 1_800_000_000)
    let saved = ClaudeAuth(
        sessionKey: "sk-ant-sid01-stored-key-123456",
        expiresAt: exp,
        organizationId: "org-123",
        organizationName: "Personal",
        signedOut: false
    )
    ClaudeAuthStore.save(saved, url: file)
    let loaded = ClaudeAuthStore.load(url: file)
    check(loaded == saved, "round-trip matches: \(loaded)")

    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
    check(perms == 0o600, "permissions 0600, got \(String(describing: perms))")

    ClaudeAuthStore.clear(url: file)
    let cleared = ClaudeAuthStore.load(url: file)
    check(!cleared.isSignedIn && cleared.organizationId == nil && cleared.organizationName == nil && cleared.signedOut,
          "clear wipes key and marks signedOut: \(cleared)")

    let legacy = Data(#"{"sessionKey":"sk-ant-sid01-legacy-123456"}"#.utf8)
    try legacy.write(to: file)
    let decodedLegacy = ClaudeAuthStore.load(url: file)
    check(decodedLegacy.isSignedIn && !decodedLegacy.signedOut, "legacy missing signedOut defaults false")
}

func testWebUserAgent() {
    let expected = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15"
    check(WebUserAgent.current == expected, "Safari UA: \(WebUserAgent.current)")
    check(WebUserAgent.make(safariVersion: "18.6").contains("Version/18.6 Safari/605.1.15"), "version helper")
}
