import Foundation

let mediaTests: [(String, () throws -> Void)] = [
    ("testMediaModeReadsConfig", testMediaModeReadsConfig),
    ("testMediaModeOther", testMediaModeOther),
    ("testMediaSectionShows", testMediaSectionShows),
    ("testMediaRailFitsTabsAndElbow", testMediaRailFitsTabsAndElbow),
    ("testSettingMediaKeepsRestOfConfig", testSettingMediaKeepsRestOfConfig),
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
