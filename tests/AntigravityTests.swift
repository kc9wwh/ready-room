import Foundation

let antigravityTests: [(String, () throws -> Void)] = [
    ("testDaemonDescriptorsFindsT3CodeAndFiltersZeroPorts", testDaemonDescriptorsFindsT3CodeAndFiltersZeroPorts),
    ("testParseCLIUsageParsesGroupsAndBuckets", testParseCLIUsageParsesGroupsAndBuckets),
    ("testParseSummaryStillParsesDaemonResponse", testParseSummaryStillParsesDaemonResponse),
    ("testFetchPrefersDaemonThenFallsBackToCLI", testFetchPrefersDaemonThenFallsBackToCLI),
    ("testResolveCLILookupOrder", testResolveCLILookupOrder),
    ("testUsageCacheRoundTrip", testUsageCacheRoundTrip),
]

private func approx(_ a: Double?, _ b: Double) -> Bool {
    guard let a else { return false }
    return abs(a - b) < 0.0001
}

private func writeJSON(_ obj: [String: Any], to url: URL, mtime: Date) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = try JSONSerialization.data(withJSONObject: obj)
    try data.write(to: url)
    try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: url.path)
}

func testDaemonDescriptorsFindsT3CodeAndFiltersZeroPorts() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent("agy-home-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: home) }

    let older = Date(timeIntervalSince1970: 1_700_000_000)
    let newer = Date(timeIntervalSince1970: 1_700_000_100)

    let geminiDaemon = home.appendingPathComponent(".gemini/antigravity/daemon", isDirectory: true)
    try writeJSON(["pid": 111, "csrfToken": "dead-tok", "httpPort": 10000],
                  to: geminiDaemon.appendingPathComponent("ls_dead.json"), mtime: newer.addingTimeInterval(10))
    try writeJSON(["pid": 222, "csrfToken": "live-tok", "httpPort": 10001, "httpsPort": 10002],
                  to: geminiDaemon.appendingPathComponent("ls_live.json"), mtime: older)
    try writeJSON(["pid": 0, "csrfToken": "zero-pid", "httpPort": 10003],
                  to: geminiDaemon.appendingPathComponent("ls_badpid.json"), mtime: newer.addingTimeInterval(20))

    let t3Daemon = home.appendingPathComponent(".t3/userdata/providers/antigravity/abc123/antigravity-acp/daemon", isDirectory: true)
    try writeJSON(["pid": 333, "csrfToken": "t3-tok", "httpPort": 49674, "httpsPort": 0],
                  to: t3Daemon.appendingPathComponent("cli_49674.json"), mtime: newer)

    var checkedPIDs: [pid_t] = []
    let found = AntigravityClient.daemonDescriptors(home: home, isAlive: { pid in
        checkedPIDs.append(pid)
        return pid == 222 || pid == 333
    })

    check(!checkedPIDs.contains(0), "pid 0 must never be passed to isAlive")
    check(found.count == 2, "expected 2 live descriptors, got \(found.count): \(found)")
    guard found.count == 2 else { return }
    check(found[0].token == "t3-tok" && found[0].httpPort == 49674 && found[0].httpsPort == nil,
          "newest T3 descriptor with zero httpsPort stripped: \(found[0])")
    check(found[1].token == "live-tok" && found[1].httpPort == 10001 && found[1].httpsPort == 10002,
          "older gemini descriptor second: \(found[1])")
}

func testParseCLIUsageParsesGroupsAndBuckets() {
    let payload: [String: Any] = [
        "status": "SUCCESS",
        "command": [
            "name": "usage",
            "data": [
                "groups": [
                    [
                        "name": "Gemini Models",
                        "buckets": [
                            [
                                "id": "gemini-weekly",
                                "name": "Weekly Limit Remaining",
                                "description": "You have used some of your weekly limit.",
                                "window": "weekly",
                                "remaining_fraction": 0.77,
                                "reset_time": "2027-01-02T23:47:40Z",
                            ],
                            [
                                "id": "gemini-5h",
                                "name": "Five Hour Limit Remaining",
                                "description": "Separate from your weekly limit.",
                                "window": "5h",
                                "remaining_fraction": 0.95,
                                "reset_time": "2027-01-02T04:05:15Z",
                            ],
                        ],
                    ],
                    [
                        "name": "Claude and GPT models",
                        "buckets": [
                            ["id": "3p-weekly", "window": "weekly", "remaining_fraction": 1],
                            ["id": "3p-5h", "window": "5h", "remaining_fraction": 1],
                        ],
                    ],
                ],
            ],
        ],
    ]

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    guard let u = AntigravityClient.parseCLIUsage(payload, now: now) else {
        return check(false, "expected CLI usage to parse")
    }
    check(u.fetchedAt == now, "fetchedAt preserved")
    check(u.groups.count == 2, "expected 2 groups, got \(u.groups.count)")
    guard u.groups.count == 2 else { return }

    let gemini = u.groups[0]
    check(gemini.name == "GEMINI", "gemini name \(gemini.name)")
    check(approx(gemini.session?.used, 5), "5h bucket lands in session despite 'weekly' in description: \(String(describing: gemini.session))")
    check(gemini.session?.length == 5 * 3600, "session length")
    check(gemini.session?.resetsAt == iso8601("2027-01-02T04:05:15Z"), "session reset")
    check(approx(gemini.weekly?.used, 23), "weekly used \(String(describing: gemini.weekly))")
    check(gemini.weekly?.length == 7 * 86_400, "weekly length")
    check(gemini.weekly?.resetsAt == iso8601("2027-01-02T23:47:40Z"), "weekly reset")

    let thirdParty = u.groups[1]
    check(thirdParty.name == "CLAUDE+GPT", "third party name \(thirdParty.name)")
    check(approx(thirdParty.session?.used, 0) && thirdParty.session?.resetsAt == nil, "3p session")
    check(approx(thirdParty.weekly?.used, 0) && thirdParty.weekly?.resetsAt == nil, "3p weekly")

    var failed = payload
    failed["status"] = "ERROR"
    check(AntigravityClient.parseCLIUsage(failed, now: now) == nil, "non-SUCCESS status returns nil")
}

func testParseSummaryStillParsesDaemonResponse() {
    let payload: [String: Any] = [
        "response": [
            "groups": [
                [
                    "displayName": "Gemini Models",
                    "buckets": [
                        [
                            "bucketId": "gemini-5h",
                            "displayName": "5-hour",
                            "remainingFraction": 0.6,
                            "resetTime": "2027-01-02T05:00:00Z",
                        ],
                        [
                            "bucketId": "gemini-weekly",
                            "displayName": "Weekly",
                            "remaining": ["remainingFraction": 0.25],
                            "resetTime": "2027-01-05T00:00:00Z",
                        ],
                    ],
                ],
            ],
        ],
    ]
    guard let u = AntigravityClient.parseSummary(payload) else {
        return check(false, "expected summary to parse")
    }
    check(u.groups.count == 1 && u.groups[0].name == "GEMINI", "group \(u.groups)")
    check(approx(u.groups[0].session?.used, 40), "session used \(String(describing: u.groups[0].session))")
    check(approx(u.groups[0].weekly?.used, 75), "weekly used \(String(describing: u.groups[0].weekly))")
}

func testFetchPrefersDaemonThenFallsBackToCLI() throws {
    let summaryJSON: [String: Any] = [
        "response": [
            "groups": [
                ["displayName": "Gemini Models", "buckets": [["bucketId": "5h", "remainingFraction": 0.8]]],
            ],
        ],
    ]
    let cliJSON = try JSONSerialization.data(withJSONObject: [
        "status": "SUCCESS",
        "command": [
            "data": [
                "groups": [
                    ["name": "Gemini Models", "buckets": [["window": "5h", "remaining_fraction": 0.5]]],
                ],
            ],
        ],
    ])
    let statusJSON: [String: Any] = [
        "userStatus": [
            "cascadeModelConfigData": [
                "clientModelConfigs": [
                    ["label": "Gemini Pro", "quotaInfo": ["remainingFraction": 0.4]],
                ],
            ],
        ],
    ]
    let desc = AntigravityClient.Descriptor(token: "tok", httpPort: 49674, httpsPort: nil)

    // 1. Daemon succeeds -> skips legacyServers and runCLI, sends empty body for RetrieveUserQuotaSummary.
    var legacyCalled = false
    var cliCalled = false
    var capturedSummaryBody: [String: Any]?
    let r1 = blocking {
        await AntigravityClient.fetch(
            descriptors: [desc],
            legacyServers: { legacyCalled = true; return [] },
            cliPath: { "/fake/agy" },
            post: { _, method, _, body in
                if method == "RetrieveUserQuotaSummary" {
                    capturedSummaryBody = body
                    return summaryJSON
                }
                return nil
            },
            ports: { _ in [] },
            runCLI: { _ in cliCalled = true; return cliJSON }
        )
    }
    if case .success(let u) = r1 {
        check(approx(u.groups.first?.session?.used, 20), "daemon result \(u)")
    } else {
        check(false, "expected daemon success, got \(String(describing: r1))")
    }
    check(!legacyCalled && !cliCalled, "daemon success must not invoke legacyServers or runCLI")
    check(capturedSummaryBody?.isEmpty == true, "RetrieveUserQuotaSummary body should be empty, got \(String(describing: capturedSummaryBody))")

    // 2. Daemon empty -> falls back to CLI.
    let r2 = blocking {
        await AntigravityClient.fetch(
            descriptors: [],
            legacyServers: { [] },
            cliPath: { "/fake/agy" },
            post: { _, _, _, _ in nil },
            ports: { _ in [] },
            runCLI: { _ in cliJSON }
        )
    }
    if case .success(let u) = r2 {
        check(approx(u.groups.first?.session?.used, 50), "CLI fallback result \(u)")
    } else {
        check(false, "expected CLI fallback success, got \(String(describing: r2))")
    }

    // 3. Daemon present but unresponsive -> falls back to CLI.
    let r3 = blocking {
        await AntigravityClient.fetch(
            descriptors: [desc],
            legacyServers: { [] },
            cliPath: { "/fake/agy" },
            post: { _, _, _, _ in nil },
            ports: { _ in [] },
            runCLI: { _ in cliJSON }
        )
    }
    if case .success(let u) = r3 {
        check(approx(u.groups.first?.session?.used, 50), "unresponsive daemon CLI fallback \(u)")
    } else {
        check(false, "expected CLI fallback after daemon failure, got \(String(describing: r3))")
    }

    // 4. Nothing running and no CLI -> .notRunning.
    let r4 = blocking {
        await AntigravityClient.fetch(
            descriptors: [],
            legacyServers: { [] },
            cliPath: { nil },
            post: { _, _, _, _ in nil },
            ports: { _ in [] },
            runCLI: { _ in nil }
        )
    }
    check(r4 == .failure(.notRunning), "expected .notRunning, got \(String(describing: r4))")

    // 5. CLI present but returns nil or invalid JSON -> .noResponse.
    let r5a = blocking {
        await AntigravityClient.fetch(
            descriptors: [],
            legacyServers: { [] },
            cliPath: { "/fake/agy" },
            post: { _, _, _, _ in nil },
            ports: { _ in [] },
            runCLI: { _ in nil }
        )
    }
    let r5b = blocking {
        await AntigravityClient.fetch(
            descriptors: [],
            legacyServers: { [] },
            cliPath: { "/fake/agy" },
            post: { _, _, _, _ in nil },
            ports: { _ in [] },
            runCLI: { _ in Data("not-json".utf8) }
        )
    }
    check(r5a == .failure(.noResponse) && r5b == .failure(.noResponse), "expected .noResponse for nil/invalid CLI")

    // 6. RetrieveUserQuotaSummary fails, GetUserStatus succeeds -> metadata included in GetUserStatus body.
    var capturedStatusBody: [String: Any]?
    let r6 = blocking {
        await AntigravityClient.fetch(
            descriptors: [desc],
            legacyServers: { [] },
            cliPath: { nil },
            post: { _, method, _, body in
                if method == "GetUserStatus" {
                    capturedStatusBody = body
                    return statusJSON
                }
                return nil
            },
            ports: { _ in [] },
            runCLI: { _ in nil }
        )
    }
    if case .success(let u) = r6 {
        check(approx(u.groups.first?.session?.used, 60), "GetUserStatus result \(u)")
    } else {
        check(false, "expected GetUserStatus success, got \(String(describing: r6))")
    }
    check(capturedStatusBody?["metadata"] != nil, "GetUserStatus body should include metadata")
}

func testResolveCLILookupOrder() {
    let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
    let local = "/Users/test/.local/bin/agy"
    let brew = "/opt/homebrew/bin/agy"
    let usr = "/usr/local/bin/agy"
    let custom = "/custom/bin/agy"

    check(AntigravityClient.resolveCLI(home: home, isExecutable: { $0 == local || $0 == brew }, loginShell: { custom }) == local,
          "prefers ~/.local/bin/agy")
    check(AntigravityClient.resolveCLI(home: home, isExecutable: { $0 == brew || $0 == usr }, loginShell: { custom }) == brew,
          "then /opt/homebrew/bin/agy")
    check(AntigravityClient.resolveCLI(home: home, isExecutable: { $0 == usr }, loginShell: { custom }) == usr,
          "then /usr/local/bin/agy")
    check(AntigravityClient.resolveCLI(home: home, isExecutable: { $0 == custom }, loginShell: { "banner\n  \(custom)  \n" }) == custom,
          "then trimmed last absolute path from login shell")
    check(AntigravityClient.resolveCLI(home: home, isExecutable: { _ in false }, loginShell: { custom }) == nil,
          "nil when none are executable")
}

func testUsageCacheRoundTrip() {
    let suite = "ready-room-agy-test-\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        return check(false, "failed to create isolated UserDefaults")
    }
    defer { defaults.removePersistentDomain(forName: suite) }

    check(AntigravityClient.loadCached(defaults: defaults) == nil, "empty cache initially")
    let sample = AntigravityUsage(
        groups: [
            QuotaGroup(
                name: "GEMINI",
                session: QuotaWindow(used: 12.5, resetsAt: Date(timeIntervalSince1970: 1_700_003_600), length: 5 * 3600),
                weekly: QuotaWindow(used: 34.0, resetsAt: Date(timeIntervalSince1970: 1_700_500_000), length: 7 * 86_400)
            ),
        ],
        fetchedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
    AntigravityClient.saveCached(sample, defaults: defaults)
    check(AntigravityClient.loadCached(defaults: defaults) == sample, "round trip matches")
}
