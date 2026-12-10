import Foundation

/// The "browser" block of config.json: whether WEB shows in the column, the drawer's key, the rail's pinned
/// launchers (⌘1-5), the quick links along the bottom bars and the Library's groups.
struct BrowserConfig: Equatable {
    static let maxLaunchers = 5

    var enabled = true
    var hotkey = "ctrl+opt+b"
    /// The drawer's own cookies and sign-ins, apart from the rail's; off by default.
    var separateSession = false
    var launchers: [BrowserLink] = BrowserConfig.defaultLaunchers
    var quickLinks: [BrowserLink] = BrowserConfig.defaultQuickLinks
    var library: [BrowserLibraryGroup] = BrowserConfig.defaultLibrary

    init() {}

    init(json: [String: Any]) {
        enabled = (json["enabled"] as? Bool) ?? enabled
        hotkey = (json["hotkey"] as? String) ?? hotkey
        separateSession = (json["separateSession"] as? Bool) ?? separateSession
        if let raw = json["launchers"] as? [Any] {
            launchers = Array(Self.links(raw).prefix(Self.maxLaunchers))
        }
        if let raw = json["quickLinks"] as? [Any] { quickLinks = Self.links(raw) }
        if let raw = json["library"] as? [Any] {
            library = raw.compactMap { item in
                guard let g = item as? [String: Any], let name = g["name"] as? String, !name.isEmpty else { return nil }
                return BrowserLibraryGroup(name: name.uppercased(), role: (g["role"] as? String) ?? "railCore",
                                           links: Self.links((g["links"] as? [Any]) ?? []))
            }
        }
    }

    /// Links with a label and a web address; anything else is dropped.
    private static func links(_ raw: [Any]) -> [BrowserLink] {
        raw.compactMap { item in
            guard let d = item as? [String: Any], let label = d["label"] as? String, !label.isEmpty,
                  let text = d["url"] as? String else { return nil }
            let lower = text.lowercased()
            let full = lower.hasPrefix("http://") || lower.hasPrefix("https://") ? text : "https://" + text
            guard let url = BrowserAddress.web(full) else { return nil }
            return BrowserLink(label: label.uppercased(), url: url)
        }
    }

    private static func link(_ label: String, _ url: String) -> BrowserLink {
        BrowserLink(label: label, url: URL(string: url) ?? URL(fileURLWithPath: "/"))
    }

    static let defaultLaunchers = [
        link("FLEET", "https://fleetdm.com"), link("GITHUB", "https://github.com"),
        link("GMAIL", "https://mail.google.com"), link("CAL", "https://calendar.google.com"),
        link("SLACK", "https://app.slack.com"),
    ]

    static let defaultQuickLinks = [
        link("FLEET DOCS", "https://fleetdm.com/docs"), link("OSQUERY SCHEMA", "https://fleetdm.com/tables"),
        link("PULL REQUESTS", "https://github.com/pulls"),
    ]

    static let defaultLibrary = [
        BrowserLibraryGroup(name: "ENGINEERING", role: "info", links: [
            link("GITHUB · PRS", "https://github.com/pulls"), link("GITHUB · ISSUES", "https://github.com/issues"),
            link("FLEET DOCS", "https://fleetdm.com/docs"), link("OSQUERY SCHEMA", "https://fleetdm.com/tables"),
        ]),
        BrowserLibraryGroup(name: "PERSONAL", role: "cap", links: [
            link("GMAIL", "https://mail.google.com"), link("CALENDAR", "https://calendar.google.com"),
            link("SLACK", "https://app.slack.com"),
        ]),
    ]
}

/// Keeps the drawer's global key in step with config.json: a changed key, or WEB being turned on or off,
/// re-registers or releases it; anything else leaves the registered key alone.
enum BrowserHotkey {
    enum Change: Equatable {
        case register(HotkeySpec)
        case unregister
        case keep
    }

    static func change(from old: BrowserConfig?, to new: BrowserConfig, registered: HotkeySpec?) -> Change {
        guard new.enabled, let spec = HotkeySpec(new.hotkey) else {
            return registered == nil ? .keep : .unregister
        }
        if old?.enabled == true, old?.hotkey == new.hotkey, registered == spec { return .keep }
        return .register(spec)
    }
}
