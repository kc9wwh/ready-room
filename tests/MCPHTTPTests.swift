import Foundation

let mcpHTTPTests: [(String, () throws -> Void)] = [
    ("testParseWholeRequest", testParseWholeRequest),
    ("testParseIncomplete", testParseIncomplete),
    ("testParseInvalid", testParseInvalid),
    ("testInitialize", testInitialize),
    ("testNotificationNoReply", testNotificationNoReply),
    ("testToolsList", testToolsList),
    ("testToolsCallRoutes", testToolsCallRoutes),
    ("testUnknownMethod", testUnknownMethod),
]

/// Runs async work from a synchronous test, spinning the main run loop until it's done.
func blocking<T>(_ body: @escaping @MainActor () async -> T) -> T? {
    onMain {
        let box = Box<T?>(nil)
        Task { @MainActor in box.value = await body() }
        spin(5) { box.value != nil }
        return box.value
    }
}

/// The router's reply to one JSON-RPC message, decoded.
private func rpc(_ json: String, call: @escaping (String, [String: Any]) async -> (text: String, isError: Bool) = { _, _ in ("", false) })
    -> [String: Any]? {
    guard let data = blocking({ await MCPRouter.reply(to: Data(json.utf8), tools: MissionTools.dax, call: call) }) ?? nil else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

func testParseWholeRequest() {
    let raw = "POST /dax HTTP/1.1\r\nContent-Length: 2\r\nAuthorization: Bearer t\r\n\r\n{}"
    guard case .request(let method, let path, let headers, let body, let consumed) = HTTPParse.parse(Data(raw.utf8)) else {
        return check(false, "not a request: \(HTTPParse.parse(Data(raw.utf8)))")
    }
    check(method == "POST" && path == "/dax" && headers["authorization"] == "Bearer t", "head \(method) \(path) \(headers)")
    check(body == Data("{}".utf8) && consumed == raw.utf8.count, "body \(body.count) consumed \(consumed)")
}

func testParseIncomplete() {
    check(HTTPParse.parse(Data("POST /dax HTTP/1.1\r\nContent-Length: 5\r\n\r\n{}".utf8)) == .incomplete, "short body")
    check(HTTPParse.parse(Data("POST /dax HTTP/1.1\r\nContent-Le".utf8)) == .incomplete, "unfinished headers")
}

func testParseInvalid() {
    check(HTTPParse.parse(Data("garbage\r\n\r\n".utf8)) == .invalid, "garbage")
    check(HTTPParse.parse(Data("POST /dax HTTP/1.1\r\nContent-Length: abc\r\n\r\n".utf8)) == .invalid, "bad length")
}

func testInitialize() {
    let r = rpc(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#)
    let result = r?["result"] as? [String: Any]
    check((r?["id"] as? Int) == 1 && (r?["jsonrpc"] as? String) == "2.0", "envelope \(String(describing: r))")
    check((result?["protocolVersion"] as? String) == "2025-06-18", "version \(String(describing: result))")
    check((result?["capabilities"] as? [String: Any])?["tools"] is [String: Any], "tools capability")
    check(((result?["serverInfo"] as? [String: Any])?["name"] as? String) == "ready-room", "server name")
}

func testNotificationNoReply() {
    let data = blocking { await MCPRouter.reply(to: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8),
                                                tools: MissionTools.dax, call: { _, _ in ("", false) }) }
    check(data != nil && data! == nil, "a notification got a reply")
}

func testToolsList() {
    let tools = (rpc(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)?["result"] as? [String: Any])?["tools"] as? [[String: Any]] ?? []
    check(tools.compactMap { $0["name"] as? String } == ["start_mission", "list_missions", "message_mission", "cancel_mission", "show_panel",
                                                        "browser_list_tabs", "browser_page_text"],
          "names \(tools.map { $0["name"] ?? "" })")
    check(tools.allSatisfy { ($0["inputSchema"] as? [String: Any])?["type"] as? String == "object" && $0["description"] is String },
          "schemas")
}

func testToolsCallRoutes() {
    let seen = Box<(String, [String: Any])?>(nil)
    let r = rpc(#"{"jsonrpc":"2.0","id":"a","method":"tools/call","params":{"name":"start_mission","arguments":{"title":"x"}}}"#) { name, args in
        seen.value = (name, args)
        return ("handled \(args["title"] as? String ?? "")", false)
    }
    let result = r?["result"] as? [String: Any]
    let content = result?["content"] as? [[String: Any]]
    check((r?["id"] as? String) == "a", "id \(String(describing: r?["id"]))")
    check(content?.first?["type"] as? String == "text" && content?.first?["text"] as? String == "handled x", "content \(String(describing: content))")
    check(result?["isError"] as? Bool == false && seen.value?.0 == "start_mission", "routing \(String(describing: result))")
}

func testUnknownMethod() {
    let error = rpc(#"{"jsonrpc":"2.0","id":3,"method":"resources/list"}"#)?["error"] as? [String: Any]
    check(error?["code"] as? Int == -32601, "error \(String(describing: error))")
}
