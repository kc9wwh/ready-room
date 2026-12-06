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
