import Foundation

// The pure parts of Ready Room's local MCP server (MissionServer.swift): one HTTP/1.1 request per connection, and
// MCP's JSON-RPC methods for tools. Claude Code connects to it as an `http` MCP server.

/// One HTTP request read from a connection's bytes so far.
enum HTTPParse: Equatable {
    /// More bytes are needed.
    case incomplete
    case invalid
    /// Header names are lowercased. `consumed` is how many bytes the request took.
    case request(method: String, path: String, headers: [String: String], body: Data, consumed: Int)

    /// Bigger requests are refused: Ready Room's tools take a few kilobytes at most.
    static let maxHeaderBytes = 16 * 1024
    static let maxBodyBytes = 1024 * 1024

    static func parse(_ buffer: Data) -> HTTPParse {
        let bytes = [UInt8](buffer)
        guard let end = headerEnd(bytes) else { return bytes.count > maxHeaderBytes ? .invalid : .incomplete }
        guard let head = String(bytes: bytes[..<end], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard start.count == 3, !start[0].isEmpty, start[1].hasPrefix("/"), start[2].hasPrefix("HTTP/1.") else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard !name.isEmpty else { return .invalid }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        // Chunked bodies aren't needed by Claude Code's client, so they're refused rather than misread.
        if headers["transfer-encoding"] != nil { return .invalid }
        var length = 0
        if let value = headers["content-length"] {
            guard let n = Int(value), n >= 0, n <= maxBodyBytes else { return .invalid }
            length = n
        }
        let bodyStart = end + 4
        guard bytes.count >= bodyStart + length else { return .incomplete }
        return .request(method: start[0], path: start[1], headers: headers,
                        body: Data(bytes[bodyStart..<(bodyStart + length)]), consumed: bodyStart + length)
    }

    /// Where "\r\n\r\n" starts.
    private static func headerEnd(_ b: [UInt8]) -> Int? {
        guard b.count >= 4 else { return nil }
        for i in 0...(b.count - 4) where b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10 {
            return i
        }
        return nil
    }
}

/// A tool as `tools/list` describes it. `schema` is its JSON Schema `inputSchema`.
struct MCPTool {
    let name: String
    let description: String
    let schema: [String: Any]
}

/// Answers one JSON-RPC message for MCP's tool methods.
enum MCPRouter {
    static let defaultProtocol = "2025-06-18"

    /// The reply's bytes, or nil for a notification (a message without an id), which gets none.
    static func reply(to body: Data, tools: [MCPTool], name: String = "ready-room",
                      call: (String, [String: Any]) async -> (text: String, isError: Bool)) async -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: body) else {
            return encode(id: NSNull(), error: (-32700, "Parse error"))
        }
        guard let message = object as? [String: Any], let method = message["method"] as? String else {
            return encode(id: (object as? [String: Any])?["id"] ?? NSNull(), error: (-32600, "Invalid request"))
        }
        guard let id = message["id"] else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            return encode(id: id, result: [
                "protocolVersion": params["protocolVersion"] as? String ?? defaultProtocol,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": name, "version": "1"],
            ])
        case "ping":
            return encode(id: id, result: [:])
        case "tools/list":
            return encode(id: id, result: ["tools": tools.map {
                ["name": $0.name, "description": $0.description, "inputSchema": $0.schema] as [String: Any]
            }])
        case "tools/call":
            guard let tool = params["name"] as? String, tools.contains(where: { $0.name == tool }) else {
                return encode(id: id, error: (-32602, "Unknown tool: \(params["name"] as? String ?? "none given")"))
            }
            let answer = await call(tool, params["arguments"] as? [String: Any] ?? [:])
            return encode(id: id, result: ["content": [["type": "text", "text": answer.text]], "isError": answer.isError])
        default:
            return encode(id: id, error: (-32601, "Method not found: \(method)"))
        }
    }

    private static func encode(id: Any, result: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func encode(id: Any, error: (code: Int, message: String)) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id,
                                                     "error": ["code": error.code, "message": error.message]])
    }
}
