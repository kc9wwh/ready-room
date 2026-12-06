import Foundation

// MEDIA, the section that was AUDIO: Spotify (AUDIO) or Plex (VIDEO), switched from the tabs under MEDIA
// on the rail or from the menu. Both write `"media"` in config.json, so they can't disagree.

enum MediaMode: String {
    case audio, video

    init(config value: Any?) {
        self = (value as? String).flatMap { MediaMode(rawValue: $0.lowercased()) } ?? .audio
    }

    var other: MediaMode { self == .audio ? .video : .audio }
    /// Label on the rail tab.
    var tab: String { rawValue.uppercased() }
    /// JSON text for config.json.
    var literal: String { "\"\(rawValue)\"" }
}

enum MediaSection {
    /// AUDIO keeps AUDIO's old rule (only while Spotify has a track); VIDEO stays once chosen.
    static func shows(mode: MediaMode, spotifyShowing: Bool) -> Bool {
        mode == .video || spotifyShowing
    }

    // The rail reads, top to bottom: MEDIA, the tabs, then an empty block that carries the elbow.
    static let codeHeight: CGFloat = 24
    static let tabHeight: CGFloat = 20
    static let gap: CGFloat = 4

    static func tabsHeight(_ tabs: Int) -> CGFloat {
        tabs == 0 ? 0 : CGFloat(tabs) * tabHeight + CGFloat(tabs - 1) * gap
    }

    /// The least height that fits the rail's blocks; the section grows to it if its content is shorter.
    static func railMinHeight(tabs: Int, elbow: CGFloat) -> CGFloat {
        tabs == 0 ? 0 : codeHeight + tabsHeight(tabs) + elbow + 2 * gap
    }
}

/// Plex Web in the VIDEO slot: where it loads from, and how far to zoom it out.
enum PlexWeb {
    static let defaultURL = URL(string: "https://app.plex.tv/desktop")!

    /// `plex.url` from config.json: app.plex.tv, or a server's own `/web`. Anything but http(s) is ignored.
    static func url(config value: Any?) -> URL {
        let text = ((value as? String) ?? "").trimmingCharacters(in: .whitespaces)
        guard let u = URL(string: text), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else { return defaultURL }
        return u
    }

    /// Plex hides its subtitle and audio menu below about 512 CSS px (found in the spike), so the page is
    /// zoomed out until it lays out this wide.
    static let cssWidth: CGFloat = 520
    static let minZoom: CGFloat = 0.45

    /// Page zoom for a web view `width` points wide on screen.
    static func zoom(width: CGFloat) -> CGFloat {
        min(1, max(minZoom, width / cssWidth))
    }

    /// Pauses whatever Plex is playing; runs when VIDEO is put away, so it doesn't keep playing unseen.
    static let pauseScript = "document.querySelectorAll('video, audio').forEach(function (m) { m.pause(); }); true"
}
