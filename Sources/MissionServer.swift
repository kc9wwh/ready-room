import Foundation
import Network

/// Ready Room's local MCP server: Dax's mission tools on `POST /dax`, and the missions' `issue_link` on
/// `POST /mission`. It listens on 127.0.0.1 only, on a port the system picks, and every request needs a bearer token
/// made at launch (Dax's) or per run (each mission's, which also says whose folder it is). Claude Code reads the URL
/// and token from a 0600 config file passed with `--mcp-config`.
final class MissionServer: @unchecked Sendable {
    static let daxName = MissionTools.daxServer
    static let missionName = MissionTools.missionServer

    private let control: MissionControl
    private let panel: DaxPanelModel?
    private weak var browser: BrowserToolSource?
    private let queue = DispatchQueue(label: "ready-room.mission-server")
    private let lock = NSLock()
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var daxToken = ""
    /// Each mission run's token, and its folder.
    private var missionTokens: [String: String] = [:]
    private var configDir: URL?

    init(control: MissionControl, panel: DaxPanelModel? = nil, browser: BrowserToolSource? = nil) {
        self.control = control
        self.panel = panel
        self.browser = browser
    }

    /// Starts listening and writes Dax's config file. Returns its path.
    func start() throws -> String {
        stop()
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let l = try NWListener(using: params)
        let ready = DispatchSemaphore(value: 0)
        let failure = LockedBox<Error?>(nil)
        l.stateUpdateHandler = { state in
            switch state {
            case .ready: ready.signal()
            case .failed(let e):
                failure.set(e)
                ready.signal()
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        l.start(queue: queue)
        guard ready.wait(timeout: .now() + 3) == .success, failure.get() == nil, let p = l.port?.rawValue, p != 0 else {
            l.cancel()
            throw failure.get() ?? ClaudeRunError.launchFailed("The mission server didn't start")
        }
        l.stateUpdateHandler = { state in
            if case .failed(let e) = state { NSLog("Ready Room: mission server stopped: %@", e.localizedDescription) }
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ready-room-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let token = Self.makeToken()
        lock.withLock {
            listener = l
            port = p
            daxToken = token
            configDir = dir
        }
        return try writeConfig(name: Self.daxName, path: "/dax", token: token, file: "dax.json", in: dir, port: p)
    }

    /// A config for one mission run: a new token mapped to its folder. Nil while the server is stopped.
    func missionConfig(for folder: String) -> String? {
        let token = Self.makeToken()
        let state: (dir: URL, port: UInt16)? = lock.withLock {
            guard listener != nil, let dir = configDir else { return nil }
            missionTokens[token] = folder
            return (dir, port)
        }
        guard let state else { return nil }
        do {
            return try writeConfig(name: Self.missionName, path: "/mission", token: token,
                                   file: "mission-\(UUID().uuidString).json", in: state.dir, port: state.port)
        } catch {
            NSLog("Ready Room: couldn't write a mission's MCP config: %@", error.localizedDescription)
            return nil
        }
    }

    func stop() {
        let (l, dir): (NWListener?, URL?) = lock.withLock {
            defer {
                listener = nil
                configDir = nil
                missionTokens = [:]
                daxToken = ""
            }
            return (listener, configDir)
        }
        l?.cancel()
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    // MARK: Config files

    private func writeConfig(name: String, path: String, token: String, file: String, in dir: URL, port: UInt16) throws -> String {
        let config: [String: Any] = ["mcpServers": [name: [
            "type": "http",
            "url": "http://127.0.0.1:\(port)\(path)",
            "headers": ["Authorization": "Bearer \(token)"],
        ]]]
        let data = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys, .withoutEscapingSlashes])
        let url = dir.appendingPathComponent(file)
        guard FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        return url.path
    }

    /// 32 random bytes as hex, from the system's secure generator.
    private static func makeToken() -> String {
        var rng = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
    }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPParse.parse(buffer) {
            case .incomplete:
                if isComplete || error != nil { return connection.cancel() }
                self.receive(connection, buffer: buffer)
            case .invalid:
                self.respond(connection, 400)
            case .request(let method, let path, let headers, let body, _):
                self.handle(connection, method: method, path: path, headers: headers, body: body)
            }
        }
    }

    private func handle(_ connection: NWConnection, method: String, path: String, headers: [String: String], body: Data) {
        guard path == "/dax" || path == "/mission" else { return respond(connection, 404) }
        guard method == "POST" else { return respond(connection, 405, extra: "Allow: POST\r\n") }
        let given = headers["authorization"].flatMap { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : nil } ?? ""
        let (dax, folder): (Bool, String?) = lock.withLock {
            (path == "/dax" && !daxToken.isEmpty && Self.same(given, daxToken),
             path == "/mission" ? missionTokens.first { Self.same(given, $0.key) }?.value : nil)
        }
        guard dax || folder != nil else { return respond(connection, 401) }
        let control = self.control
        let panel = self.panel
        let browser = self.browser
        Task {
            let reply: Data?
            if let folder {
                reply = await MCPRouter.reply(to: body, tools: MissionTools.mission, name: Self.missionName) { name, args in
                    await MissionTools.callMission(name, args, folder: folder, fetch: IssueTemplate.live)
                }
            } else {
                reply = await MCPRouter.reply(to: body, tools: MissionTools.dax, name: Self.daxName) { name, args in
                    let request = ToolRequest(name: name, args: args)
                    return await MissionTools.callDaxAsync(request.name, request.args, control: control, panel: panel,
                                                           browser: browser)
                }
            }
            if let reply { self.respond(connection, 200, body: reply) } else { self.respond(connection, 202) }
        }
    }

    private func respond(_ connection: NWConnection, _ status: Int, body: Data = Data(), extra: String = "") {
        let reasons = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 405: "Method Not Allowed"]
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "Error")\r\nContent-Length: \(body.count)\r\nConnection: close\r\n" + extra
        if !body.isEmpty { head += "Content-Type: application/json\r\n" }
        connection.send(content: Data((head + "\r\n").utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// Compares every byte, so how long a wrong token takes says nothing about how close it was.
    private static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// A tool call carried to the main actor. The arguments are plain JSON values from JSONSerialization.
private struct ToolRequest: @unchecked Sendable {
    let name: String
    let args: [String: Any]
}

/// A value shared between the listener's queue and the thread waiting for it.
private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func get() -> T { lock.withLock { value } }
    func set(_ v: T) { lock.withLock { value = v } }
}

/// Lets the mission runner reach the server that's built after it, without keeping it alive.
final class WeakRef<T: AnyObject>: @unchecked Sendable {
    weak var value: T?
}
