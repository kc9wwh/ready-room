import Foundation

/// Settings from ~/.config/ready-room/config.json. Every key is optional; missing ones fall back to defaults.
struct AppConfig {
    static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/ready-room", isDirectory: true)
    static let url = directory.appendingPathComponent("config.json")

    var theme = "titan"
    var glass = GlassStyle(on: false, tint: GlassStyle.defaultTint)
    var colors: [String: String] = [:]

    var wxBase = ""
    var lat: Double?
    var lon: Double?
    var tempUnit = "fahrenheit"
    var windUnit = "mph"
    var precipUnit = "inch"

    var top: Double = 6
    var left: Double = 14
    var bottom: Double = 14
    var width: Double = 360
    var railWidth = Double(LCARSSpec.railColumn)
    var scale: Double = 1
    var backdropOpacity: Double = 0
    var backdropBlur: Double = 0
    var screen = 0

    var hour24 = true
    var atmosEnabled = true
    var atmosHours = 6
    var atmosAlertTone = true
    var atmosVoice = ""
    var registry = "NX-76884"

    var agendaDays = 7
    var includeAllDay = true
    var hideDeclined = true
    var excludeCalendars: [String] = []
    var excludeTitles: [String] = []

    var claudeEnabled = true
    var claudeSource: ClaudeSource = .web
    var claudeRefreshMinutes: Double = 10
    var antigravityEnabled = true
    var spotifyEnabled = true
    /// What the MEDIA section shows: Spotify (audio) or Plex (video). `"media"` in config.json.
    var media: MediaMode = .audio
    /// Where VIDEO loads Plex Web from. `plex.url` in config.json.
    var plexURL: URL = PlexWeb.defaultURL
    /// Spectrum analyzer in the AUDIO section, from a Core Audio tap of Spotify's output.
    var spotifyAnalyzer = true
    var tasksEnabled = true
    /// COMMS, the push-to-talk voice assistant; off unless `dax.enabled`.
    var dax = DaxConfig()
    /// System telemetry section in the COMMS side panel (`"specs"` in config.json).
    var specs = SystemSpecsConfig()
    /// The header's Slack readout and its hidden probe page (`"slack"` in config.json).
    var slack = SlackConfig()
    /// Additional app launchers in the COMMS side panel's QUICK section (`"quick.apps"` in config.json).
    var quickApps: [QuickAppConfig] = []

    /// Pace coloring: how far ahead of an even burn rate a meter may run before it turns yellow, then red.
    var paceEnabled = true
    var paceWarnWithin: Double = 5
    var paceAlertOver: Double = 10

    var loadError: String?

    static func load() -> AppConfig {
        guard let data = try? Data(contentsOf: url) else { return AppConfig() }
        return load(data: data)
    }

    static func load(data: Data) -> AppConfig {
        var c = AppConfig()
        guard let root = parseJSON(data) as? [String: Any] else {
            c.loadError = "CONFIG.JSON IS NOT VALID JSON"
            return c
        }
        c.theme = str(root["theme"]) ?? c.theme
        c.glass = GlassStyle(on: root["glass"], tint: num(root["glassTint"]))
        c.colors = (root["colors"] as? [String: String]) ?? [:]
        c.wxBase = (str(root["wxBase"]) ?? "").trimmingCharacters(in: .whitespaces)
        while c.wxBase.hasSuffix("/") { c.wxBase.removeLast() }
        c.lat = num(root["lat"])
        c.lon = num(root["lon"])
        let units = dict(root["units"])
        c.tempUnit = str(units["temp"]) ?? c.tempUnit
        c.windUnit = str(units["wind"]) ?? c.windUnit
        c.precipUnit = str(units["precip"]) ?? c.precipUnit

        let l = dict(root["layout"])
        c.top = num(l["top"]) ?? c.top
        c.left = num(l["left"]) ?? c.left
        c.bottom = num(l["bottom"]) ?? c.bottom
        c.width = num(l["width"]) ?? c.width
        c.railWidth = num(l["railWidth"]) ?? c.railWidth
        c.scale = max(0.5, min(3, num(l["scale"]) ?? c.scale))
        c.backdropOpacity = max(0, min(1, num(l["backdropOpacity"]) ?? c.backdropOpacity))
        c.backdropBlur = max(0, num(l["backdropBlur"]) ?? c.backdropBlur)
        c.screen = Int(num(l["screen"]) ?? 0)

        c.hour24 = (root["hour24"] as? Bool) ?? c.hour24
        let atmos = dict(root["atmos"])
        c.atmosEnabled = (atmos["enabled"] as? Bool) ?? c.atmosEnabled
        c.atmosHours = max(0, min(12, Int(num(atmos["hours"]) ?? Double(c.atmosHours))))
        c.atmosAlertTone = (atmos["alertTone"] as? Bool) ?? c.atmosAlertTone
        c.atmosVoice = (str(atmos["voice"]) ?? c.atmosVoice).trimmingCharacters(in: .whitespacesAndNewlines)
        c.registry = str(root["registry"]) ?? c.registry

        let a = dict(root["agenda"])
        c.agendaDays = max(1, min(31, Int(num(a["days"]) ?? Double(c.agendaDays))))
        c.includeAllDay = (a["includeAllDay"] as? Bool) ?? c.includeAllDay
        c.hideDeclined = (a["hideDeclined"] as? Bool) ?? c.hideDeclined
        c.excludeCalendars = arr(a["excludeCalendars"]).compactMap { str($0) }
        c.excludeTitles = arr(a["excludeTitles"]).compactMap { str($0) }

        let claude = dict(root["claude"])
        c.claudeEnabled = (claude["enabled"] as? Bool) ?? c.claudeEnabled
        c.claudeSource = ClaudeSource(config: claude["source"])
        c.claudeRefreshMinutes = max(5, num(claude["refreshMinutes"]) ?? c.claudeRefreshMinutes)
        c.antigravityEnabled = (dict(root["antigravity"])["enabled"] as? Bool) ?? c.antigravityEnabled
        let spotify = dict(root["spotify"])
        c.spotifyEnabled = (spotify["enabled"] as? Bool) ?? c.spotifyEnabled
        c.spotifyAnalyzer = (spotify["analyzer"] as? Bool) ?? c.spotifyAnalyzer
        c.media = MediaMode(config: root["media"])
        c.plexURL = PlexWeb.url(config: dict(root["plex"])["url"])
        c.tasksEnabled = (dict(root["tasks"])["enabled"] as? Bool) ?? c.tasksEnabled
        c.dax = DaxConfig(json: dict(root["dax"]))
        c.specs = SystemSpecsConfig(json: dict(root["specs"]))
        c.slack = SlackConfig(json: dict(root["slack"]))
        let quick = dict(root["quick"])
        var seenApps = Set<String>()
        c.quickApps = arr(quick["apps"]).compactMap { raw -> QuickAppConfig? in
            let item = dict(raw)
            guard let label = str(item["label"]), let bundleID = str(item["bundleID"]) else { return nil }
            let app = QuickAppConfig(label: label, bundleID: bundleID)
            guard !app.label.isEmpty, !app.bundleID.isEmpty, seenApps.insert(app.bundleID).inserted else { return nil }
            return app
        }
        c.quickApps = Array(c.quickApps.prefix(QuickAppConfig.maxConfiguredApps))
        let pace = dict(root["pace"])
        c.paceEnabled = (pace["enabled"] as? Bool) ?? c.paceEnabled
        c.paceWarnWithin = num(pace["warnWithin"]) ?? c.paceWarnWithin
        c.paceAlertOver = num(pace["alertOver"]) ?? c.paceAlertOver
        return c
    }

    static func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Changes `"theme"` in the file in place, keeping the rest of the user's formatting.
    static func setTheme(_ name: String) { setTopLevel("theme", "\"\(name)\"") }

    /// Changes `"glass"` in the file in place.
    static func setGlass(on: Bool) { setTopLevel("glass", on ? "true" : "false") }

    /// Changes `"glassTint"` in the file in place, rounded to two places.
    static func setGlassTint(_ tint: Double) { setTopLevel("glassTint", String(format: "%.2f", tint)) }

    /// Changes `"media"` in the file in place.
    static func setMedia(_ mode: MediaMode) { setTopLevel("media", mode.literal) }

    /// Sets `claude.source` in the file in place, keeping the rest of the user's formatting.
    static func setClaudeSource(_ source: ClaudeSource) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        try? settingClaudeSource(source, in: text).write(to: url, atomically: true, encoding: .utf8)
    }

    static func settingClaudeSource(_ source: ClaudeSource, in text: String) -> String {
        if let updated = DaxConfig.settingKey("source", inBlock: "claude", to: source.literal, in: text) {
            return updated
        }
        return settingTopLevel("claude", to: "{ \"source\": \(source.literal) }", in: text)
    }

    private static func setTopLevel(_ key: String, _ literal: String) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        try? settingTopLevel(key, to: literal, in: text).write(to: url, atomically: true, encoding: .utf8)
    }

    /// `text` with `"key": literal` (literal is JSON text such as "\"dark\""), replacing the key's string or scalar
    /// value if it's there, otherwise inserted right after the opening brace.
    static func settingTopLevel(_ key: String, to literal: String, in text: String) -> String {
        let pattern = "\"\(NSRegularExpression.escapedPattern(for: key))\"\\s*:\\s*(\"[^\"]*\"|[^,}\\s]+)"
        if firstMatch(pattern, in: text) != nil {
            return rx(pattern)?.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length),
                                                         withTemplate: NSRegularExpression.escapedTemplate(for: "\"\(key)\": \(literal)")) ?? text
        }
        guard let brace = text.firstIndex(of: "{") else { return text }
        var out = text
        out.insert(contentsOf: "\n  \"\(key)\": \(literal),", at: out.index(after: brace))
        return out
    }

    /// Sets `dax.<key>` in the file in place; `literal` is JSON text ("\"panel\"", "true"). No `dax` block, no write.
    static func setDax(_ key: String, _ literal: String) {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let updated = DaxConfig.settingKey(key, to: literal, in: text) else { return }
        try? updated.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Adds an ALWAYS ALLOW rule to `dax.allowExtra`, unless a saved rule already covers it, then calls `tick`
    /// so the app reads the file again.
    static func addDaxAllow(_ rule: String, tick: () -> Void = {}) {
        let current = load().dax.allowExtra
        guard !AllowRules.covered(rule, by: current) else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: current + [rule], options: [.withoutEscapingSlashes]),
              let literal = String(data: data, encoding: .utf8) else { return }
        setDax("allowExtra", literal)
        tick()
    }
}

/// One user-configured app in QUICK. The bundle ID is its stable identity across launches and config reloads.
struct QuickAppConfig: Equatable, Identifiable {
    static let maxConfiguredApps = 6
    static let maxLabelLength = 8

    let label: String
    let bundleID: String
    var id: String { bundleID }

    init(label: String, bundleID: String) {
        let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.label = String(normalized.prefix(Self.maxLabelLength))
        self.bundleID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Settings for the Slack readout (`"slack"` in config.json).
struct SlackConfig: Equatable {
    var enabled = true
    /// Optional Slack Web page zoom (`0.8`–`2.0`), for tuning text and UI scale.
    var zoom: Double = 1.0

    init() {}

    init(json d: [String: Any]) {
        enabled = (d["enabled"] as? Bool) ?? enabled
        zoom = max(0.8, min(2, num(d["zoom"]) ?? zoom))
    }
}

/// Title rules from `agenda.excludeTitles`: plain text matches anywhere in the title (case-insensitive);
/// an entry written as /pattern/ is a regular expression.
struct TitleFilter {
    private let needles: [String]
    private let patterns: [NSRegularExpression]

    init(_ entries: [String]) {
        var n: [String] = [], p: [NSRegularExpression] = []
        for raw in entries {
            let e = raw.trimmingCharacters(in: .whitespaces)
            if e.count > 2, e.hasPrefix("/"), e.hasSuffix("/") {
                if let r = try? NSRegularExpression(pattern: String(e.dropFirst().dropLast()), options: [.caseInsensitive]) { p.append(r) }
            } else if !e.isEmpty {
                n.append(e.lowercased())
            }
        }
        needles = n
        patterns = p
    }

    func hides(_ title: String) -> Bool {
        let lower = title.lowercased()
        if needles.contains(where: { lower.contains($0) }) { return true }
        let range = NSRange(location: 0, length: (title as NSString).length)
        return patterns.contains { $0.firstMatch(in: title, range: range) != nil }
    }
}
