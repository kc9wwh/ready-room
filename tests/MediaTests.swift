import Foundation

let mediaTests: [(String, () throws -> Void)] = [
    ("testMediaModeReadsConfig", testMediaModeReadsConfig),
    ("testMediaModeOther", testMediaModeOther),
    ("testMediaSectionShows", testMediaSectionShows),
    ("testMediaRailFitsTabsAndElbow", testMediaRailFitsTabsAndElbow),
    ("testMediaTabsMatchRailAndClickWindow", testMediaTabsMatchRailAndClickWindow),
    ("testSettingMediaKeepsRestOfConfig", testSettingMediaKeepsRestOfConfig),
    ("testPlexWebURLFromConfig", testPlexWebURLFromConfig),
    ("testPlexWebZoomFitsFullPlayerMenu", testPlexWebZoomFitsFullPlayerMenu),
    ("testPlexWebFullscreenZoomAndFraming", testPlexWebFullscreenZoomAndFraming),
    ("testVideoCornerRadius", testVideoCornerRadius),
    ("testMediaTransitionInterpolation", testMediaTransitionInterpolation),
    ("testMediaSlotHeightWithoutSpotify", testMediaSlotHeightWithoutSpotify),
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
    // Each tab is a rail panel, then one gap before the elbow block carries the frame's outer curve.
    let h = MediaSection.railMinHeight(tabs: 2, elbow: 48)
    check(h == 2 * MediaSection.tabHeight + MediaSection.gap + 48 + MediaSection.gap, "two tabs: \(h)")
    check(MediaSection.railMinHeight(tabs: 2, elbow: 48, bars: 22) == h + 22, "frame bars sit outside the tab stack")
    check(MediaSection.railMinHeight(tabs: 0, elbow: 48) == 0, "no tabs: no minimum")
    check(MediaSection.tabsHeight(2) == 2 * MediaSection.tabHeight + MediaSection.gap, "tab group height")
    check(MediaSection.tabHeight == 44, "a tab is a rail panel")
    check(MediaSection.gap == LCARSSpec.panelGap, "5 between rail panels")
}

func testMediaTabsMatchRailAndClickWindow() {
    // AUDIO / VIDEO always; DECK only while VIDEO is up. The rail and the click window read this one list.
    check(MediaSection.tabs(media: .audio) == [.audio, .video], "audio tabs")
    check(MediaSection.tabs(media: .video) == [.audio, .video, .deck], "video tabs")
    // The lit tab follows the media view; DECK lights while its flyout is out.
    check(MediaSection.activeTab(media: .audio, deckOpen: false) == .audio, "audio lit")
    check(MediaSection.activeTab(media: .video, deckOpen: false) == .video, "video lit")
    check(MediaSection.activeTab(media: .video, deckOpen: true) == .deck, "deck lit while open")
    check(MediaSection.activeTab(media: .audio, deckOpen: true) == .audio, "deck doesn't light when it isn't shown")
    // A click maps to the same selection the rail draws.
    check(MediaSection.tabAction(.audio) == .show(.audio), "audio click")
    check(MediaSection.tabAction(.video) == .show(.video), "video click")
    check(MediaSection.tabAction(.deck) == .deck, "deck click")
    // The click window's tab centers line up with the rail's stacked panels.
    check(MediaSection.tabCenter(0) == MediaSection.tabHeight / 2, "first center")
    check(MediaSection.tabCenter(2) == 2 * (MediaSection.tabHeight + MediaSection.gap) + MediaSection.tabHeight / 2,
          "deck center")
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

func testPlexWebFullscreenZoomAndFraming() {
    check(PlexWeb.zoom(width: 280, fullscreen: false) == PlexWeb.zoom(width: 280), "mini zoom when not fullscreen")
    check(PlexWeb.zoom(width: 280, fullscreen: false) < 1, "mini zoom is zoomed out")
    check(PlexWeb.zoom(width: 280, fullscreen: true) == 1, "fullscreen uses 1.0 zoom")
    check(PlexWeb.shouldFrameWebView(fullscreen: false, attached: true), "frames when attached and not fullscreen")
    check(!PlexWeb.shouldFrameWebView(fullscreen: true, attached: true), "never frames while fullscreen")
    check(!PlexWeb.shouldFrameWebView(fullscreen: false, attached: false), "never frames while detached")
    check(!PlexWeb.shouldFrameWebView(fullscreen: true, attached: false), "never frames while detached & fullscreen")
}

func testVideoCornerRadius() {
    check(MediaSection.videoCornerRadius(height: 220, scale: 1, outline: false) == LCARSSpec.innerCorner, "matches the 44 pt inner corner")
    check(MediaSection.videoCornerRadius(height: 220, scale: 2, outline: false) == 88, "scales inner corner")
    check(MediaSection.videoCornerRadius(height: 20, scale: 1, outline: false) == 10, "clamps to half height while animating")
    check(MediaSection.videoCornerRadius(height: 220, scale: 1, outline: true) == LCARSSpec.innerCorner, "the outline theme strokes the same elbow, so the video hugs it too")
    check(MediaSection.videoCornerRadius(height: 0, scale: 1, outline: false) == 0, "zero height has zero radius")
}

func testMediaTransitionInterpolation() {
    let g0 = MediaTransition.progress(from: 0, to: 1, elapsed: 0)
    check(g0.value == 0 && !g0.done, "grow starts at 0")
    let gMid = MediaTransition.progress(from: 0, to: 1, elapsed: MediaTransition.growDuration / 2)
    check(gMid.value > 0.5 && !gMid.done, "grow uses easeOut (> 0.5 at midpoint): \(gMid.value)")
    let gEnd = MediaTransition.progress(from: 0, to: 1, elapsed: MediaTransition.growDuration)
    check(gEnd.value == 1 && gEnd.done, "grow finishes at 1")

    let s0 = MediaTransition.progress(from: 1, to: 0, elapsed: 0)
    check(s0.value == 1 && !s0.done, "shrink starts at 1")
    let sMid = MediaTransition.progress(from: 1, to: 0, elapsed: MediaTransition.shrinkDuration / 2)
    check(sMid.value > 0 && sMid.value < 1 && !sMid.done, "shrink midway between 0 and 1: \(sMid.value)")
    let sEnd = MediaTransition.progress(from: 1, to: 0, elapsed: MediaTransition.shrinkDuration)
    check(sEnd.value == 0 && sEnd.done, "shrink finishes at 0")

    let rev0 = MediaTransition.progress(from: 0.4, to: 0, elapsed: 0)
    check(abs(rev0.value - 0.4) < 0.0001 && !rev0.done, "reversal starts from current value")
    let revEnd = MediaTransition.progress(from: 0.4, to: 0, elapsed: MediaTransition.shrinkDuration)
    check(revEnd.value == 0 && revEnd.done, "reversal ends at 0")

    check(MediaTransition.height(audio: 100, video: 230, expansion: 0) == 100, "height at 0")
    check(MediaTransition.height(audio: 100, video: 230, expansion: 0.5) == 165, "height at 0.5")
    check(MediaTransition.height(audio: 100, video: 230, expansion: 1) == 230, "height at 1")

    check(MediaTransition.videoOpacity(expansion: 0, opening: true) == 0, "opacity at 0")
    check(MediaTransition.videoOpacity(expansion: 1, opening: true) == 1, "opacity at 1")
    let midOp = MediaTransition.videoOpacity(expansion: 0.3, opening: false)
    check(midOp >= 0 && midOp <= 1, "opacity clamped to 0...1")
}

func testMediaSlotHeightWithoutSpotify() {
    let aspect: CGFloat = 320.0 / 260.0
    let expectedVideo = 280.0 / aspect

    let hFull = MediaSection.slotHeight(width: 280, aspect: aspect, audioHeight: nil, hasAudio: false, minAudioHeight: 94, expansion: 1)
    check(abs(hFull - expectedVideo) < 0.01, "full video height without Spotify: \(hFull)")

    let hHalf = MediaSection.slotHeight(width: 280, aspect: aspect, audioHeight: nil, hasAudio: false, minAudioHeight: 94, expansion: 0.5)
    check(abs(hHalf - expectedVideo * 0.5) < 0.01, "half video height without Spotify: \(hHalf)")

    let hFloor = MediaSection.slotHeight(width: 280, aspect: aspect, audioHeight: 70, hasAudio: true, minAudioHeight: 94, expansion: 0)
    check(hFloor == 94, "floors audio height to minAudioHeight: \(hFloor)")

    let hTall = MediaSection.slotHeight(width: 280, aspect: aspect, audioHeight: 110, hasAudio: true, minAudioHeight: 94, expansion: 0)
    check(hTall == 110, "uses taller measured audio height: \(hTall)")
}
