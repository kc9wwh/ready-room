import Foundation

let plexClientTests: [(String, () throws -> Void)] = [
    ("testPlexAuthStoreRoundTripAndPermissions", testPlexAuthStoreRoundTripAndPermissions),
    ("testPlexParsePinAndToken", testPlexParsePinAndToken),
    ("testPlexParseServersAndConnectionOrder", testPlexParseServersAndConnectionOrder),
    ("testPlexParseOnDeckItemsAndDisplay", testPlexParseOnDeckItemsAndDisplay),
    ("testPlexParseSearchItems", testPlexParseSearchItems),
    ("testPlexWebItemDeepLinkAndNavigateScript", testPlexWebItemDeepLinkAndNavigateScript),
]

func testPlexAuthStoreRoundTripAndPermissions() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("plex-auth-\(UUID().uuidString)", isDirectory: true)
    let file = dir.appendingPathComponent("plex.json")
    defer { try? FileManager.default.removeItem(at: dir) }

    let missing = PlexAuthStore.load(url: file)
    check(!missing.clientID.isEmpty, "generates non-empty clientID")
    check(missing.token == nil && missing.serverID == nil, "missing file has no token or server")

    let saved = PlexAuth(clientID: "cid-1", token: "tok-1", serverID: "srv-1")
    PlexAuthStore.save(saved, url: file)
    let loaded = PlexAuthStore.load(url: file)
    check(loaded == saved, "round-trip matches: \(loaded)")

    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
    check(perms == 0o600, "file permissions 0600, got \(String(describing: perms))")
}

func testPlexParsePinAndToken() throws {
    let pinData = Data("{\"id\":42,\"code\":\"WXYZ\"}".utf8)
    let pin = try PlexAPI.parsePin(pinData)
    check(pin == PlexPin(id: 42, code: "WXYZ"), "parsed pin: \(pin)")

    check(try PlexAPI.parsePinToken(Data("{\"authToken\":null}".utf8)) == nil, "null token is nil")
    check(try PlexAPI.parsePinToken(Data("{\"authToken\":\"\"}".utf8)) == nil, "empty token is nil")
    check(try PlexAPI.parsePinToken(Data("{\"authToken\":\"secret\"}".utf8)) == "secret", "valid token")
}

func testPlexParseServersAndConnectionOrder() throws {
    let json = """
    [
      {
        "name": "Player App",
        "clientIdentifier": "player-1",
        "provides": "player",
        "owned": true,
        "connections": [{"uri": "https://127.0.0.1:32500", "local": true, "relay": false}]
      },
      {
        "name": "Shared Server",
        "clientIdentifier": "srv-shared",
        "provides": "client,server",
        "owned": false,
        "accessToken": "tok-shared",
        "connections": [
          {"uri": "https://relay.plex.tv", "local": false, "relay": true},
          {"uri": "https://1.2.3.4:32400", "local": false, "relay": false}
        ]
      },
      {
        "name": "Home Nas",
        "clientIdentifier": "srv-home",
        "provides": "server",
        "owned": true,
        "accessToken": "tok-home",
        "connections": [
          {"uri": "https://relay-home.plex.tv", "local": false, "relay": true},
          {"uri": "http://9.8.7.6:32400", "local": false, "relay": false},
          {"uri": "https://9.8.7.6:32400", "local": false, "relay": false},
          {"uri": "http://192.168.1.50:32400", "local": true, "relay": false},
          {"uri": "https://192-168-1-50.plex.direct:32400", "local": true, "relay": false}
        ]
      }
    ]
    """
    let servers = try PlexAPI.parseServers(Data(json.utf8))
    check(servers.count == 2, "filters non-server resources: \(servers.count)")
    check(servers[0].id == "srv-home" && servers[1].id == "srv-shared", "owned server sorted first")

    let uris = servers[0].orderedConnections.map(\.uri)
    check(uris == [
        "https://192-168-1-50.plex.direct:32400",
        "http://192.168.1.50:32400",
        "https://9.8.7.6:32400",
        "http://9.8.7.6:32400",
        "https://relay-home.plex.tv",
    ], "connection order: \(uris)")
}

func testPlexParseOnDeckItemsAndDisplay() throws {
    let json = """
    {
      "MediaContainer": {
        "Metadata": [
          {
            "ratingKey": "101",
            "type": "episode",
            "title": "Duet",
            "grandparentTitle": "Star Trek: Deep Space Nine",
            "parentIndex": 1,
            "index": 19,
            "duration": 2700000,
            "viewOffset": 900000
          },
          {
            "ratingKey": "202",
            "type": "movie",
            "title": "First Contact",
            "year": 1996,
            "duration": 6600000
          }
        ]
      }
    }
    """
    let items = try PlexAPI.parseItems(Data(json.utf8))
    check(items.count == 2, "parsed 2 items")

    let ep = items[0]
    check(ep.primaryTitle == "Star Trek: Deep Space Nine", "ep primary: \(ep.primaryTitle)")
    check(ep.subtitle == "Duet", "ep subtitle: \(ep.subtitle)")
    check(ep.badge == "S01E19", "ep badge: \(ep.badge)")
    check(ep.progress.map { abs($0 - 1.0 / 3.0) < 0.01 } == true, "ep progress: \(String(describing: ep.progress))")
    check(ep.timeText == "30M LEFT", "ep timeText: \(ep.timeText)")

    let mv = items[1]
    check(mv.primaryTitle == "First Contact", "movie primary: \(mv.primaryTitle)")
    check(mv.subtitle == "1996", "movie subtitle: \(mv.subtitle)")
    check(mv.badge == "MOVIE", "movie badge: \(mv.badge)")
    check(mv.progress == nil, "unwatched movie has nil progress")
    check(mv.timeText == "1H 50M", "movie timeText: \(mv.timeText)")
}

func testPlexParseSearchItems() throws {
    let json = """
    {
      "MediaContainer": {
        "Hub": [
          {
            "type": "actor",
            "Metadata": [
              {"ratingKey": "9", "type": "person", "title": "Avery Brooks"}
            ]
          },
          {
            "type": "movie",
            "Metadata": [
              {"ratingKey": "55", "type": "movie", "title": "Insurrection", "year": 1998, "duration": 6180000}
            ]
          },
          {
            "type": "episode",
            "Metadata": [
              {"ratingKey": "77", "type": "episode", "title": "In the Pale Moonlight", "grandparentTitle": "DS9", "parentIndex": 6, "index": 19, "duration": 2700000}
            ]
          }
        ]
      }
    }
    """
    let items = try PlexAPI.parseSearchItems(Data(json.utf8))
    check(items.count == 2, "skips actor hub, keeps movie and episode: \(items.count)")
    check(items.map(\.id) == ["55", "77"], "search ids: \(items.map(\.id))")
}

func testPlexWebItemDeepLinkAndNavigateScript() {
    let auth = PlexAPI.authURL(clientID: "cid", code: "ABCD")
    check(auth.absoluteString.hasPrefix("https://app.plex.tv/auth#?"), "auth prefix: \(auth.absoluteString)")
    check(auth.absoluteString.contains("clientID=cid") && auth.absoluteString.contains("code=ABCD"), "auth query: \(auth.absoluteString)")

    let hash = PlexAPI.itemWebHash(serverID: "srv1", ratingKey: "12345")
    check(hash == "#!/server/srv1/details?key=%2Flibrary%2Fmetadata%2F12345", "hash: \(hash)")

    let u1 = PlexAPI.itemWebURL(base: URL(string: "https://app.plex.tv/desktop")!, serverID: "srv1", ratingKey: "12345")
    let u2 = PlexAPI.itemWebURL(base: URL(string: "https://app.plex.tv/desktop/")!, serverID: "srv1", ratingKey: "12345")
    let expected = "https://app.plex.tv/desktop/#!/server/srv1/details?key=%2Flibrary%2Fmetadata%2F12345"
    check(u1.absoluteString == expected && u2.absoluteString == expected, "deep link: \(u1.absoluteString) / \(u2.absoluteString)")

    let js = PlexAPI.navigateScript(hash: hash)
    check(js.contains("window.location.hash") && js.contains("12345"), "navigate script: \(js)")
}
