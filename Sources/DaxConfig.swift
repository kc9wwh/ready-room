import Foundation

/// The `dax` block of config.json: COMMS, the push-to-talk voice assistant. Every key is optional.
struct DaxConfig: Equatable {
    var enabled = false
    /// Her name as the panel shows it.
    var name = "DAX"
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
    /// How long the panel stays after she stops talking; 0 keeps it until closed.
    var autoCloseSeconds: Double = 8
    var newSessionDaily = true
    var pauseSpotify = true
    /// Starts each message with what the panel shows (time, weather, calendar, tasks), so she can answer
    /// from it without looking anything up.
    var briefing = true

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        workdir = Self.expand("~/repos/dax", home: home)
        voice = Self.expand("~/.voicemode/voices/dax", home: home)
    }

    init(json d: [String: Any], home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.init(home: home)
        enabled = (d["enabled"] as? Bool) ?? enabled
        if let n = str(d["name"])?.trimmingCharacters(in: .whitespaces), !n.isEmpty { name = n.uppercased() }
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
        pauseSpotify = (d["pauseSpotify"] as? Bool) ?? pauseSpotify
        briefing = (d["briefing"] as? Bool) ?? briefing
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
