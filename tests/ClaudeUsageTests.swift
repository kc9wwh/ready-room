import Foundation

let claudeUsageTests: [(String, () throws -> Void)] = [
    ("testClaudeUsageParsesWindows", testClaudeUsageParsesWindows),
    ("testClaudeUsageCreditsWhenEnabled", testClaudeUsageCreditsWhenEnabled),
    ("testClaudeUsageCreditsMissingOrDisabled", testClaudeUsageCreditsMissingOrDisabled),
    ("testClaudeUsageCreditsAreCents", testClaudeUsageCreditsAreCents),
    ("testClaudeUsageDecodesCacheWithoutCredits", testClaudeUsageDecodesCacheWithoutCredits),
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
