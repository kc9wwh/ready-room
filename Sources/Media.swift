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
    static let codeHeight: CGFloat = 20
    static let tabHeight: CGFloat = 20
    static let gap: CGFloat = 4
    /// Radius of the concave InnerCorner where a section meets its bottom bar.
    static let innerCorner: CGFloat = 22

    static func tabsHeight(_ tabs: Int) -> CGFloat {
        tabs == 0 ? 0 : CGFloat(tabs) * tabHeight + CGFloat(tabs - 1) * gap
    }

    /// The least height that fits the rail's blocks; the section grows to it if its content is shorter.
    static func railMinHeight(tabs: Int, elbow: CGFloat) -> CGFloat {
        tabs == 0 ? 0 : codeHeight + tabsHeight(tabs) + elbow + 2 * gap
    }

    /// Bottom-left radius for VIDEO so it hugs the 22 pt InnerCorner without clipping during shrink.
    static func videoCornerRadius(height: CGFloat, scale: CGFloat, outline: Bool) -> CGFloat {
        guard !outline, height > 0, scale > 0 else { return 0 }
        return min(innerCorner * scale, height / 2)
    }

    static func slotHeight(width: CGFloat, aspect: CGFloat, audioHeight: CGFloat?,
                           hasAudio: Bool, minAudioHeight: CGFloat, expansion: Double) -> CGFloat {
        let audioH: CGFloat = hasAudio ? max(minAudioHeight, audioHeight ?? 0) : 0
        let videoH = width / aspect
        return MediaTransition.height(audio: audioH, video: videoH, expansion: expansion)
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

    /// Fullscreen uses unzoomed 1.0 layout; mini mode zooms out so Plex keeps its full menu.
    static func zoom(width: CGFloat, fullscreen: Bool) -> CGFloat {
        fullscreen ? 1 : zoom(width: width)
    }

    /// Only re-frame the WKWebView while it's attached to our container and not in WebKit fullscreen.
    static func shouldFrameWebView(fullscreen: Bool, attached: Bool) -> Bool {
        !fullscreen && attached
    }

    /// Pauses whatever Plex is playing; runs when VIDEO is put away, so it doesn't keep playing unseen.
    static let pauseScript = "document.querySelectorAll('video, audio').forEach(function (m) { m.pause(); }); true"
    static let exitFullscreenScript = "if (document.fullscreenElement) { document.exitFullscreen(); } true"
}

/// Pure transition math for smoothly growing and shrinking MEDIA between AUDIO and VIDEO.
enum MediaTransition {
    static let growDuration: TimeInterval = 0.28
    static let shrinkDuration: TimeInterval = 0.22

    static func easeOut(_ t: Double) -> Double {
        let c = max(0, min(1, t))
        return 1 - pow(1 - c, 3)
    }

    static func easeInOut(_ t: Double) -> Double {
        let c = max(0, min(1, t))
        return c < 0.5 ? 4 * c * c * c : 1 - pow(-2 * c + 2, 3) / 2
    }

    static func progress(from: Double, to: Double, elapsed: TimeInterval) -> (value: Double, done: Bool) {
        if abs(to - from) < 0.001 { return (to, true) }
        let duration = to > from ? growDuration : shrinkDuration
        let t = max(0, min(1, elapsed / duration))
        let eased = to > from ? easeOut(t) : easeInOut(t)
        return (from + (to - from) * eased, t >= 1)
    }

    static func height(audio: CGFloat, video: CGFloat, expansion: Double) -> CGFloat {
        let p = max(0, min(1, expansion))
        return audio + (video - audio) * CGFloat(p)
    }

    static func videoOpacity(expansion: Double, opening: Bool) -> Double {
        let p = max(0, min(1, expansion))
        return min(1, p * (opening ? 2.5 : 1.6))
    }
}
