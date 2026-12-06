import Foundation

let mediaTests: [(String, () throws -> Void)] = [
    ("testMediaModeReadsConfig", testMediaModeReadsConfig),
    ("testMediaModeOther", testMediaModeOther),
    ("testMediaSectionShows", testMediaSectionShows),
    ("testMediaRailFitsTabsAndElbow", testMediaRailFitsTabsAndElbow),
    ("testSettingMediaKeepsRestOfConfig", testSettingMediaKeepsRestOfConfig),
    ("testPlexWebURLFromConfig", testPlexWebURLFromConfig),
    ("testPlexWebZoomFitsFullPlayerMenu", testPlexWebZoomFitsFullPlayerMenu),
]

func testMediaModeReadsConfig() {
    check(MediaMode(config: "video") == .video, "video")
    check(MediaMode(config: "audio") == .audio, "audio")
    check(MediaMode(config: "VIDEO") == .video, "case doesn't matter")
    check(MediaMode(config: nil) == .audio, "missing: audio, as before MEDIA existed")
    check(MediaMode(config: "plex") == .audio, "unknown: audio")
    check(MediaMode(config: 3) == .audio, "not a string: audio")
}

func testMediaModeOther() {
    check(MediaMode.audio.other == .video && MediaMode.video.other == .audio, "flips")
    check(MediaMode.audio.tab == "AUDIO" && MediaMode.video.tab == "VIDEO", "rail tab labels")
}

func testMediaSectionShows() {
    // AUDIO keeps the old rule: only while Spotify has a track. VIDEO is always there once chosen.
    check(MediaSection.shows(mode: .audio, spotifyShowing: true), "audio with a track")
    check(!MediaSection.shows(mode: .audio, spotifyShowing: false), "audio without Spotify hides")
    check(MediaSection.shows(mode: .video, spotifyShowing: false), "video without Spotify")
    check(MediaSection.shows(mode: .video, spotifyShowing: true), "video with Spotify")
}

func testMediaRailFitsTabsAndElbow() {
    // Code block, each tab and the elbow block, with the rail's 4 pt gaps between them.
    let h = MediaSection.railMinHeight(tabs: 2, elbow: 38)
    check(h == MediaSection.codeHeight + 2 * MediaSection.tabHeight + 38 + 3 * MediaSection.gap, "two tabs: \(h)")
    check(MediaSection.railMinHeight(tabs: 0, elbow: 38) == 0, "no tabs: no minimum")
    check(MediaSection.tabsHeight(2) == 2 * MediaSection.tabHeight + MediaSection.gap, "tab group height")
}

func testSettingMediaKeepsRestOfConfig() {
    let text = "{\n  \"theme\": \"titan\",\n  \"spotify\": { \"enabled\": true }\n}\n"
    let out = AppConfig.settingTopLevel("media", to: MediaMode.video.literal, in: text)
    check(out.contains("\"media\": \"video\","), "inserted: \(out)")
    let again = AppConfig.settingTopLevel("media", to: MediaMode.audio.literal, in: out)
    check(again.contains("\"media\": \"audio\"") && !again.contains("\"video\""), "replaced: \(again)")
    check(again.contains("\"enabled\": true"), "rest kept")
}

func testPlexWebURLFromConfig() {
    check(PlexWeb.url(config: nil) == PlexWeb.defaultURL, "missing: app.plex.tv")
    check(PlexWeb.url(config: "http://plex.local:32400/web").absoluteString == "http://plex.local:32400/web", "own server")
    check(PlexWeb.url(config: "  https://app.plex.tv/desktop  ") == PlexWeb.defaultURL, "trimmed")
    check(PlexWeb.url(config: "file:///etc/passwd") == PlexWeb.defaultURL, "only http(s)")
    check(PlexWeb.url(config: "") == PlexWeb.defaultURL, "empty")
    check(PlexWeb.url(config: 7) == PlexWeb.defaultURL, "not a string")
}

func testPlexWebZoomFitsFullPlayerMenu() {
    // The spike: Plex hides its subtitle menu below about 512 CSS px, so zoom out until the page is that wide.
    let z = PlexWeb.zoom(width: 270)
    check(abs(270 / z - PlexWeb.cssWidth) < 0.5, "lays out at cssWidth: \(z)")
    check(PlexWeb.cssWidth >= 512, "wide enough for the subtitle menu")
    check(PlexWeb.zoom(width: 2000) == 1, "never zooms in")
    check(PlexWeb.zoom(width: 50) == PlexWeb.minZoom, "never unreadably small")
}
