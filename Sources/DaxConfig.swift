import Foundation

/// Where Dax appears: a flyout out of the COMMS row, or a side panel on the right edge.
enum DaxDisplay: String, CaseIterable { case flyout, panel }

/// The animation that shows her state.
enum DaxVisualizerKind: String, CaseIterable {
    case ring, bloom, mesh, scope

    var menuTitle: String {
        switch self {
        case .ring: return "Sensor Ring"
        case .bloom: return "Bloom"
        case .mesh: return "Ripple Field"
        case .scope: return "Signal Trace"
        }
    }
}

/// How hard Claude thinks about a turn: the CLI's `--effort` levels.
enum DaxEffort: String, CaseIterable {
    case low, medium, high, xhigh, max
}

/// The `dax` block of config.json: COMMS, the push-to-talk voice assistant. Every key is optional.
struct DaxConfig: Equatable {
    var enabled = false
    /// Her name as the panel shows it.
    var name = "DAX"
    /// The model her own turns run on; empty means Claude Code's default.
    var model = ""
    /// How hard her turns think; nil means Claude Code's default.
    var effort: DaxEffort?
    /// The folder `claude` runs in. Its CLAUDE.md holds the persona; its .claude/settings.json says which
    /// tools she may use without asking.
    var workdir = ""
    /// Where `claude` is; empty means ~/.local/bin/claude, then whatever a login shell finds.
    var claudePath = ""
    var hotkey = "ctrl+option+d"
    var mlxAudioURL = "http://127.0.0.1:8890/v1"
    var sttModel = "mlx-community/parakeet-tdt-0.6b-v3"
    var ttsModel = "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-4bit"
    /// A VoiceMode voice profile folder: default.wav plus voice.md with the clip's transcript.
    var voice = ""
    var maxRecordSeconds: Double = 60
    var turnTimeoutSeconds: Double = 300
    /// How long the flyout stays after she stops talking; 0 keeps it until closed. Also how long the side panel
    /// floats in front after she finishes, or after it opens while she's idle; 0, not at all.
    var autoCloseSeconds: Double = 8
    var newSessionDaily = true
    var duckMedia = true
    var duckVolume: Double = MediaDuck.defaultVolume
    var display: DaxDisplay = .flyout
    var visualizer: DaxVisualizerKind = .ring
    /// The flyout shows the visualizer instead of bars.
    var visualizerInFlyout = true
    /// Starts each message with what the panel shows (time, weather, calendar, tasks), so she can answer
    /// from it without looking anything up.
    var briefing = true
    /// Loads the speech models in mlx-audio at launch, after wake and when it comes back, so the first turn
    /// isn't slow.
    var preload = true
    /// The model away missions run on, debrief talk turns included.
    var missionModel = "sonnet"
    /// How hard away missions think, debrief talk turns included; nil means Claude Code's default.
    var missionEffort: DaxEffort?
    /// How long a mission's run may take before it's stopped. 5 to 240.
    var missionTimeoutMinutes: Double = 30
    /// What Dax and her missions may use without asking: `--allowedTools` rules, added to Dax's own settings.
    var allow: [String] = DaxConfig.defaultAllow
    /// Rules saved by ALWAYS ALLOW. Kept apart from `allow`, whose configured list replaces the defaults.
    var allowExtra: [String] = []

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        workdir = Self.expand("~/repos/dax", home: home)
        voice = Self.expand("~/.voicemode/voices/dax", home: home)
        allow = Self.defaultAllow + Self.gongScriptRules(home: home)
    }

    init(json d: [String: Any], home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.init(home: home)
        enabled = (d["enabled"] as? Bool) ?? enabled
        if let n = str(d["name"])?.trimmingCharacters(in: .whitespaces), !n.isEmpty { name = n.uppercased() }
        if let m = str(d["model"])?.trimmingCharacters(in: .whitespaces), !m.isEmpty { model = m }
        if let e = str(d["effort"])?.trimmingCharacters(in: .whitespaces).lowercased() { effort = DaxEffort(rawValue: e) }
        if let w = str(d["workdir"]), !w.isEmpty { workdir = Self.expand(w, home: home) }
        if let c = str(d["claudePath"]), !c.isEmpty { claudePath = Self.expand(c, home: home) }
        if let h = str(d["hotkey"]), !h.isEmpty { hotkey = h }
        if let u = str(d["mlxAudioURL"])?.trimmingCharacters(in: .whitespaces), !u.isEmpty {
            mlxAudioURL = u
            while mlxAudioURL.hasSuffix("/") { mlxAudioURL.removeLast() }
        }
        if let m = str(d["sttModel"]), !m.isEmpty { sttModel = m }
        if let m = str(d["ttsModel"]), !m.isEmpty { ttsModel = m }
        if let v = str(d["voice"]), !v.isEmpty { voice = Self.expand(v, home: home) }
        maxRecordSeconds = max(5, min(300, num(d["maxRecordSeconds"]) ?? maxRecordSeconds))
        turnTimeoutSeconds = max(30, min(3600, num(d["turnTimeoutSeconds"]) ?? turnTimeoutSeconds))
        autoCloseSeconds = max(0, min(600, num(d["autoCloseSeconds"]) ?? autoCloseSeconds))
        newSessionDaily = (d["newSessionDaily"] as? Bool) ?? newSessionDaily
        duckMedia = (d["duckMedia"] as? Bool) ?? (d["pauseSpotify"] as? Bool) ?? duckMedia
        duckVolume = MediaDuck.clamp(num(d["duckVolume"]) ?? duckVolume)
        if let v = str(d["display"])?.trimmingCharacters(in: .whitespaces).lowercased(), let x = DaxDisplay(rawValue: v) { display = x }
        if let v = str(d["visualizer"])?.trimmingCharacters(in: .whitespaces).lowercased(), let x = DaxVisualizerKind(rawValue: v) { visualizer = x }
        visualizerInFlyout = (d["visualizerInFlyout"] as? Bool) ?? visualizerInFlyout
        briefing = (d["briefing"] as? Bool) ?? briefing
        preload = (d["preload"] as? Bool) ?? preload
        if let m = str(d["missionModel"])?.trimmingCharacters(in: .whitespaces), !m.isEmpty { missionModel = m }
        if let e = str(d["missionEffort"])?.trimmingCharacters(in: .whitespaces).lowercased() { missionEffort = DaxEffort(rawValue: e) }
        missionTimeoutMinutes = max(5, min(240, num(d["missionTimeoutMinutes"]) ?? missionTimeoutMinutes))
        if let a = d["allow"] as? [Any] { allow = a.compactMap { str($0) }.filter { !$0.isEmpty } }
        if let a = d["allowExtra"] as? [Any] { allowExtra = a.compactMap { $0 as? String }.filter { !$0.isEmpty } }
    }

    /// `~` and `~/…` become absolute, and a trailing slash goes.
    static func expand(_ path: String, home: URL) -> String {
        var p = path.trimmingCharacters(in: .whitespaces)
        if p == "~" {
            p = home.path
        } else if p.hasPrefix("~/") {
            p = home.appendingPathComponent(String(p.dropFirst(2))).path
        }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}

// MARK: - In-place writer

extension DaxConfig {
    /// The config text with `dax.<key>` set to `literal` (JSON text: "\"panel\"", "true"), or nil if there's no
    /// `dax` object. Only that value changes; the rest of the text stays byte for byte, a leading UTF-8 byte order
    /// mark included.
    static func settingKey(_ key: String, to literal: String, in text: String) -> String? {
        settingKey(key, inBlock: "dax", to: literal, in: text)
    }

    /// The config text with `<block>.<key>` set to `literal`, or nil if `<block>` isn't a JSON object at the root.
    static func settingKey(_ key: String, inBlock block: String, to literal: String, in text: String) -> String? {
        let b = Array(text.utf8)
        let root = skipSpace(b, b.starts(with: utf8BOM) ? utf8BOM.count : 0)
        guard root < b.count, b[root] == UInt8(ascii: "{"),
              let section = valueSpan(block, inObjectAt: root, in: b), b[section.lowerBound] == UInt8(ascii: "{") else { return nil }
        if let old = valueSpan(key, inObjectAt: section.lowerBound, in: b) {
            return splice(b, old, literal)
        }
        let after = section.lowerBound + 1
        let at = after..<after
        let first = skipSpace(b, after)
        let entry = "\"\(key)\": \(literal)"
        if first >= b.count || b[first] == UInt8(ascii: "}") { return splice(b, at, entry) }
        var eol = after
        while eol < b.count, b[eol] == 0x20 || b[eol] == 0x09 { eol += 1 }
        if eol < b.count, b[eol] == 0x0A || b[eol] == 0x0D {
            // The first key is on its own line: copy that line's break and indent.
            var lineStart = eol
            while lineStart < b.count, b[lineStart] == 0x0A || b[lineStart] == 0x0D { lineStart += 1 }
            let breaks = String(decoding: b[eol..<lineStart], as: UTF8.self)
            let indent = String(decoding: b[lineStart..<first], as: UTF8.self)
            return splice(b, at, "\(breaks)\(indent)\(entry),")
        }
        return splice(b, at, "\(entry), ")
    }

    private static let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]

    private static func splice(_ b: [UInt8], _ r: Range<Int>, _ s: String) -> String {
        String(decoding: b[..<r.lowerBound] + Array(s.utf8) + b[r.upperBound...], as: UTF8.self)
    }

    private static func skipSpace(_ b: [UInt8], _ from: Int) -> Int {
        var i = from
        while i < b.count, [0x20, 0x09, 0x0A, 0x0D].contains(b[i]) { i += 1 }
        return i
    }

    /// The index just past the string that starts at `from` (a quote), honouring `\` escapes.
    private static func skipString(_ b: [UInt8], _ from: Int) -> Int? {
        var i = from + 1
        while i < b.count {
            if b[i] == UInt8(ascii: "\\") { i += 2; continue }
            if b[i] == UInt8(ascii: "\"") { return i + 1 }
            i += 1
        }
        return nil
    }

    /// The index just past the JSON value that starts at `from`.
    private static func skipValue(_ b: [UInt8], _ from: Int) -> Int? {
        guard from < b.count else { return nil }
        if b[from] == UInt8(ascii: "\"") { return skipString(b, from) }
        if b[from] == UInt8(ascii: "{") || b[from] == UInt8(ascii: "[") {
            var depth = 0, i = from
            while i < b.count {
                switch b[i] {
                case UInt8(ascii: "\""):
                    guard let e = skipString(b, i) else { return nil }
                    i = e
                    continue
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    depth -= 1
                    if depth == 0 { return i + 1 }
                default: break
                }
                i += 1
            }
            return nil
        }
        var i = from
        while i < b.count, ![0x2C, 0x7D, 0x5D, 0x20, 0x09, 0x0A, 0x0D].contains(b[i]) { i += 1 }
        return i > from ? i : nil
    }

    /// The span of `key`'s value among the direct members of the object that starts at `start`.
    private static func valueSpan(_ key: String, inObjectAt start: Int, in b: [UInt8]) -> Range<Int>? {
        let want = Array(key.utf8)
        var i = skipSpace(b, start + 1)
        while i < b.count, b[i] == UInt8(ascii: "\"") {
            guard let keyEnd = skipString(b, i) else { return nil }
            var v = skipSpace(b, keyEnd)
            guard v < b.count, b[v] == UInt8(ascii: ":") else { return nil }
            v = skipSpace(b, v + 1)
            guard let end = skipValue(b, v) else { return nil }
            if Array(b[i + 1..<keyEnd - 1]) == want { return v..<end }
            i = skipSpace(b, end)
            guard i < b.count, b[i] == UInt8(ascii: ",") else { return nil }
            i = skipSpace(b, i + 1)
        }
        return nil
    }
}
