import CoreGraphics
import Foundation

let browserTests: [(String, () throws -> Void)] = [
    ("testBrowserOpenActivatesNewTab", testBrowserOpenActivatesNewTab),
    ("testBrowserOpenStopsWhenFull", testBrowserOpenStopsWhenFull),
    ("testBrowserCloseActivatesNeighbour", testBrowserCloseActivatesNeighbour),
    ("testBrowserChangesLeaveTheOriginal", testBrowserChangesLeaveTheOriginal),
    ("testBrowserMoveKeepsTheTab", testBrowserMoveKeepsTheTab),
    ("testBrowserMoveRefusesFullOrMissing", testBrowserMoveRefusesFullOrMissing),
    ("testPopupFollowsOpener", testPopupFollowsOpener),
    ("testSplitCommandTarget", testSplitCommandTarget),
    ("testSplitSelectingPanes", testSplitSelectingPanes),
    ("testSplitRatioDrag", testSplitRatioDrag),
    ("testBrowserHotkeyChange", testBrowserHotkeyChange),
    ("testBrowserUpdateTitle", testBrowserUpdateTitle),
    ("testAddressKeepsWebURLs", testAddressKeepsWebURLs),
    ("testAddressAddsScheme", testAddressAddsScheme),
    ("testAddressSearchesWords", testAddressSearchesWords),
    ("testAddressRefusesOtherSchemes", testAddressRefusesOtherSchemes),
    ("testTabLabel", testTabLabel),
    ("testBrowserConfigDefaults", testBrowserConfigDefaults),
    ("testBrowserConfigParses", testBrowserConfigParses),
    ("testBrowserConfigDropsBadLinks", testBrowserConfigDropsBadLinks),
    ("testRailItemsOrder", testRailItemsOrder),
    ("testRailFramesStackWithGaps", testRailFramesStackWithGaps),
    ("testRailTabsShrinkToFit", testRailTabsShrinkToFit),
    ("testDrawerUnderMenuBar", testDrawerUnderMenuBar),
    ("testDrawerAroundExposedNotch", testDrawerAroundExposedNotch),
    ("testNotchHiddenBehindMenuBar", testNotchHiddenBehindMenuBar),
    ("testDrawerTabsFlankNotch", testDrawerTabsFlankNotch),
    ("testSplitPanes", testSplitPanes),
    ("testPageGate", testPageGate),
    ("testRailPanelPlacement", testRailPanelPlacement),
    ("testLauncherFindsItsTab", testLauncherFindsItsTab),
    ("testRailPageClearsTheFrame", testRailPageClearsTheFrame),
    ("testDrawerPageBetweenTheRails", testDrawerPageBetweenTheRails),
    ("testHandleText", testHandleText),
    ("testSafariUserAgent", testSafariUserAgent),
    ("testPopupOpensInSameTabSet", testPopupOpensInSameTabSet),
    ("testPopupCloseReturnsToOpener", testPopupCloseReturnsToOpener),
    ("testPopupCloseWithoutOpenerUsesNeighbour", testPopupCloseWithoutOpenerUsesNeighbour),
    ("testBookmarksFallBackToConfig", testBookmarksFallBackToConfig),
    ("testBookmarksRoundTripAndAdd", testBookmarksRoundTripAndAdd),
    ("testUnreadableBookmarksFallBack", testUnreadableBookmarksFallBack),
    ("testRailSessionRoundTrip", testRailSessionRoundTrip),
    ("testRailSessionDropsInvalidActiveTab", testRailSessionDropsInvalidActiveTab),
    ("testDownloadNeverOverwrites", testDownloadNeverOverwrites),
    ("testMediaCaptureOnlyAllowsWebOrigins", testMediaCaptureOnlyAllowsWebOrigins),
    ("testBrowserDaxPromptIncludesPageContext", testBrowserDaxPromptIncludesPageContext),
    ("testQuickAccessShortcutMatchesMacOS", testQuickAccessShortcutMatchesMacOS),
]

private func url(_ s: String) -> URL { URL(string: s)! }

private func set(_ n: Int) -> BrowserTabSet {
    (0..<n).reduce(BrowserTabSet()) { tabs, i in tabs.opening(BrowserTab(url: url("https://example.com/\(i)"))) }
}

func testBrowserOpenActivatesNewTab() {
    let tab = BrowserTab(url: url("https://github.com"))
    let tabs = set(2).opening(tab)
    check(tabs.tabs.count == 3, "three tabs")
    check(tabs.activeID == tab.id, "the new tab is active")
    check(tabs.tabs.last == tab, "added at the end")
}

func testBrowserOpenStopsWhenFull() {
    let full = set(BrowserTabSet.maxTabs)
    check(!full.canOpen, "a full set can't open more")
    check(full.opening(BrowserTab(url: nil)) == full, "opening on a full set changes nothing")
}

func testBrowserCloseActivatesNeighbour() {
    let tabs = set(3)
    let ids = tabs.tabs.map(\.id)
    let middle = tabs.activating(ids[1]).closing(ids[1])
    check(middle.activeID == ids[2], "closing the active tab moves to the next")
    let last = tabs.activating(ids[2]).closing(ids[2])
    check(last.activeID == ids[1], "closing the last moves back one")
    let other = tabs.activating(ids[0]).closing(ids[2])
    check(other.activeID == ids[0], "closing another tab keeps the active one")
    check(set(1).closing(set(1).tabs[0].id).tabs.count == 1, "an unknown id changes nothing")
    let one = set(1)
    check(one.closing(one.tabs[0].id).activeID == nil, "the last tab leaves nothing active")
}

func testBrowserChangesLeaveTheOriginal() {
    let tabs = set(2)
    _ = tabs.opening(BrowserTab(url: nil))
    _ = tabs.closing(tabs.tabs[0].id)
    check(tabs.tabs.count == 2, "the original set is unchanged")
}

func testBrowserMoveKeepsTheTab() {
    let rail = set(2)
    let drawer = set(1)
    let moving = rail.tabs[0]
    guard let moved = BrowserTabMove.move(moving.id, from: rail, to: drawer) else {
        return check(false, "the move happens")
    }
    check(moved.from.tabs.count == 1, "it leaves the rail")
    check(moved.to.tabs.last == moving, "the same tab, id and page, arrives in the drawer")
    check(moved.to.activeID == moving.id, "active in its new window")
}

func testBrowserMoveRefusesFullOrMissing() {
    let rail = set(1)
    check(BrowserTabMove.move(UUID(), from: rail, to: set(1)) == nil, "a tab that isn't there can't move")
    check(BrowserTabMove.move(rail.tabs[0].id, from: rail, to: set(BrowserTabSet.maxTabs)) == nil,
          "a full window takes no more")
}

func testPopupFollowsOpener() {
    let opener = set(1)
    let id = opener.activeID!
    let popup = BrowserTab(url: url("https://slack.com/oauth"))
    let withPopup = BrowserPopupRules.opened(popup, opener: id, in: opener)
    let child = BrowserTab(url: url("https://slack.com/oauth/next"))
    let chain = BrowserPopupRules.opened(child, opener: popup.id, in: withPopup)
    let openers = [popup.id: id, child.id: popup.id]
    guard let moved = BrowserTabMove.move(id, from: chain, to: set(1), openers: openers) else {
        return check(false, "the move happens")
    }
    check(moved.moved == [id, popup.id, child.id], "the popup, then its popup, follow: \(moved.moved)")
    check(!moved.from.contains(popup.id) && !moved.from.contains(child.id), "they leave the old window")
    check(moved.to.contains(popup.id) && moved.to.contains(child.id), "and arrive with the opener")
    check(moved.to.activeID == id, "the opener is the one shown")
    let almost = set(BrowserTabSet.maxTabs - 1)
    let room = BrowserTabSet(tabs: almost.tabs, activeID: almost.activeID)
    let tight = BrowserTabMove.move(id, from: chain, to: room, openers: openers)
    check(tight?.moved == [id], "no room: only the opener goes")
}

func testSplitCommandTarget() {
    let a = UUID(), b = UUID()
    check(BrowserSplit.target(left: a, right: b, split: false, focus: .right) == a, "unsplit: the active tab")
    check(BrowserSplit.target(left: a, right: b, split: true, focus: .left) == a, "split left")
    check(BrowserSplit.target(left: a, right: b, split: true, focus: .right) == b, "split right")
    check(BrowserSplit.target(left: a, right: nil, split: true, focus: .right) == a, "no second page: the active tab")
    check(BrowserSplit.target(left: a, right: a, split: true, focus: .right) == a, "one page twice: still that tab")
    check(BrowserSplit.pane(of: b, left: a, right: b) == .right, "the second is the right pane")
    check(BrowserSplit.pane(of: UUID(), left: a, right: b) == nil, "an unmounted tab has no pane")
}

func testSplitSelectingPanes() {
    let a = UUID(), b = UUID(), c = UUID()
    var s = BrowserSplit.selecting(c, left: a, right: b, split: true, focus: .right)
    check(s.left == a && s.right == c && s.focus == .right, "a new tab takes the focused pane")
    s = BrowserSplit.selecting(a, left: a, right: b, split: true, focus: .right)
    check(s.left == a && s.right == b && s.focus == .left, "picking a shown tab focuses its pane")
    s = BrowserSplit.selecting(c, left: a, right: b, split: true, focus: .left)
    check(s.left == c && s.right == b && s.focus == .left, "the left pane takes it when focused")
    s = BrowserSplit.selecting(c, left: a, right: b, split: false, focus: .right)
    check(s.left == c && s.focus == .left, "unsplit: the picked tab is the active one")
}

func testSplitRatioDrag() {
    check(BrowserSplit.ratio(start: 0.5, translation: 100, in: 1000) == 0.6, "drag right")
    check(BrowserSplit.ratio(start: 0.5, translation: -1000, in: 1000) == 0.25, "clamped thin")
    check(BrowserSplit.ratio(start: 0.5, translation: 1000, in: 1000) == 0.75, "clamped wide")
    check(BrowserSplit.ratio(start: 0.5, translation: 100, in: 0) == 0.5, "no width, no change")
    check(BrowserSplit.ratio(at: 500, in: 1000) == 0.5, "the divider's x")
    check(BrowserSplit.ratio(at: 10, in: 1000) == 0.25, "x is clamped too")
}

func testBrowserHotkeyChange() {
    let base = BrowserConfig()
    guard let spec = HotkeySpec(base.hotkey) else { return check(false, "the default key parses") }
    check(BrowserHotkey.change(from: nil, to: base, registered: nil) == .register(spec), "the first config registers")
    check(BrowserHotkey.change(from: base, to: base, registered: spec) == .keep, "the same key stays")
    check(BrowserHotkey.change(from: base, to: base, registered: nil) == .register(spec), "a failed register retries")
    var changed = base
    changed.hotkey = "ctrl+opt+w"
    check(BrowserHotkey.change(from: base, to: changed, registered: spec) == .register(HotkeySpec("ctrl+opt+w")!),
          "a new key re-registers")
    var off = base
    off.enabled = false
    check(BrowserHotkey.change(from: base, to: off, registered: spec) == .unregister, "turning WEB off releases the key")
    check(BrowserHotkey.change(from: off, to: off, registered: nil) == .keep, "nothing registered, nothing to release")
    var bad = base
    bad.hotkey = "nope"
    check(BrowserHotkey.change(from: base, to: bad, registered: spec) == .unregister, "an unreadable key releases the old one")
}

func testBrowserUpdateTitle() {
    let tabs = set(1)
    let id = tabs.tabs[0].id
    let next = tabs.updating(id, url: url("https://slack.com"), title: "Slack")
    check(next.tabs[0].title == "Slack" && next.tabs[0].url == url("https://slack.com"), "title and url change")
    check(next.tabs[0].id == id, "same tab")
}

func testAddressKeepsWebURLs() {
    check(BrowserAddress.resolve("https://github.com/pulls") == url("https://github.com/pulls"), "https kept")
    check(BrowserAddress.resolve("  http://localhost:8080/x ") == url("http://localhost:8080/x"), "trimmed, http kept")
}

func testAddressAddsScheme() {
    check(BrowserAddress.resolve("fleetdm.com/docs") == url("https://fleetdm.com/docs"), "bare host gets https")
    check(BrowserAddress.resolve("localhost:3000") == url("http://localhost:3000"), "localhost gets http")
}

func testAddressSearchesWords() {
    let found = BrowserAddress.resolve("osquery schema & tables")
    check(found?.host == "www.google.com", "words search")
    check(found?.absoluteString.contains("q=osquery%20schema%20%26%20tables") == true, "the query is escaped")
    check(BrowserAddress.resolve("   ") == nil, "blank does nothing")
}

func testAddressRefusesOtherSchemes() {
    for bad in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "ftp://x.com", "about:blank"] {
        check(BrowserAddress.resolve(bad) == nil, "\(bad) refused")
    }
}

func testTabLabel() {
    check(BrowserAddress.label(BrowserTab(url: url("https://www.github.com/x"), title: "")) == "GITHUB.COM", "host")
    check(BrowserAddress.label(BrowserTab(url: url("https://a.com"), title: "Pull requests")) == "PULL REQUESTS", "title")
    check(BrowserAddress.label(BrowserTab(url: nil)) == "NEW TAB", "blank")
}

func testBrowserConfigDefaults() {
    let c = BrowserConfig()
    check(c.enabled, "on by default")
    check(c.launchers.map(\.label) == ["FLEET", "GITHUB", "GMAIL", "CAL", "SLACK"], "the five pinned launchers")
    check(!c.quickLinks.isEmpty && !c.library.isEmpty, "quick links and a library")
    check(c.hotkey == "ctrl+opt+b", "the drawer's key")
    check(!c.separateSession, "one shared session by default")
}

func testBrowserConfigParses() {
    let c = BrowserConfig(json: [
        "enabled": false, "hotkey": "ctrl+opt+w", "separateSession": true,
        "launchers": [["label": "Pylon", "url": "https://app.usepylon.com"]],
        "quickLinks": [["label": "Docs", "url": "fleetdm.com/docs"]],
        "library": [["name": "Customers", "role": "info", "links": [["label": "Gong", "url": "https://gong.io"]]]],
    ])
    check(!c.enabled, "enabled read")
    check(c.hotkey == "ctrl+opt+w", "hotkey read")
    check(c.separateSession, "the drawer's own session read")
    check(c.launchers == [BrowserLink(label: "PYLON", url: url("https://app.usepylon.com"))], "launchers read")
    check(c.quickLinks.first?.url == url("https://fleetdm.com/docs"), "a bare host gets https")
    check(c.library.first?.name == "CUSTOMERS" && c.library.first?.role == "info", "group read")
    check(c.library.first?.links.count == 1, "group links read")
}

func testBrowserConfigDropsBadLinks() {
    let c = BrowserConfig(json: [
        "launchers": [["label": "x", "url": "javascript:alert(1)"], ["url": "https://a.com"],
                      ["label": "1", "url": "https://1.com"], ["label": "2", "url": "https://2.com"],
                      ["label": "3", "url": "https://3.com"], ["label": "4", "url": "https://4.com"],
                      ["label": "5", "url": "https://5.com"], ["label": "6", "url": "https://6.com"]],
    ])
    check(c.launchers.map(\.label) == ["1", "2", "3", "4", "5"], "bad links dropped, at most five pinned")
}

func testRailItemsOrder() {
    let tabs = set(2).activating(set(2).tabs[0].id)
    let launchers = BrowserConfig().launchers
    let items = BrowserRail.items(launchers: launchers, tabs: tabs)
    check(items.count == 5 + 1 + 2 + 1, "launchers, divider, tabs, +")
    check(items[0].code == "⌘1" && items[0].label == "FLEET", "launchers carry their key")
    check(items[5].kind == .divider && items[5].label == "TABS 02", "the divider counts the tabs")
    check(items[6].code == "01", "tabs are numbered")
    check(items.last?.kind == .add, "+ last")
    let full = BrowserRail.items(launchers: launchers, tabs: set(BrowserTabSet.maxTabs))
    check(full.last?.kind != .add, "no + on a full set")
}

func testRailFramesStackWithGaps() {
    let items = BrowserRail.items(launchers: BrowserConfig().launchers, tabs: set(3))
    let frames = BrowserRailLayout.frames(items: items, height: 700)
    check(frames.first?.minY == BrowserRailLayout.top, "starts under the top elbow")
    for (a, b) in zip(frames, frames.dropFirst()) {
        check(abs(b.minY - a.maxY - LCARSSpec.panelGap) < 0.01, "5 apart")
    }
    check((frames.last?.maxY ?? 0) <= 700 - BrowserRailLayout.bottomRoom, "clear of the bottom elbow")
}

func testRailTabsShrinkToFit() {
    let items = BrowserRail.items(launchers: BrowserConfig().launchers, tabs: set(BrowserTabSet.maxTabs))
    let frames = BrowserRailLayout.frames(items: items, height: 620)
    check((frames.last?.maxY ?? 0) <= 620 - BrowserRailLayout.bottomRoom, "a full rail still fits")
    let tabHeights = zip(items, frames).filter { if case .tab = $0.0.kind { return true }; return false }.map(\.1.height)
    check(tabHeights.allSatisfy { $0 >= BrowserRailLayout.minTab }, "never under the smallest tab")
}

private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
private let notchLeft = CGRect(x: 0, y: 950, width: 660, height: 32)
private let notchRight = CGRect(x: 852, y: 950, width: 660, height: 32)

func testDrawerUnderMenuBar() {
    let s = BrowserScreen(frame: laptop, visible: CGRect(x: 0, y: 0, width: 1512, height: 950), safeTop: 32,
                          auxLeft: notchLeft, auxRight: notchRight)
    let d = BrowserDrawerGeometry.drawerRect(s)
    check(d.maxY == 950, "hangs from the menu bar")
    check(abs(d.midX - laptop.midX) < 0.5, "centered")
    check(d.minX >= BrowserDrawerGeometry.margin, "clear of the screen's sides")
    let h = BrowserDrawerGeometry.handleRect(s)
    check(h.maxY == 950 && abs(h.midX - laptop.midX) < 0.5, "the handle hangs top center")
    check(BrowserDrawerGeometry.notch(s) == nil, "the menu bar covers the notch")
}

func testDrawerAroundExposedNotch() {
    let s = BrowserScreen(frame: laptop, visible: CGRect(x: 0, y: 0, width: 1512, height: 982), safeTop: 32,
                          auxLeft: notchLeft, auxRight: notchRight)
    check(BrowserDrawerGeometry.notch(s) == 660...852, "the notch between the two top areas")
    let d = BrowserDrawerGeometry.drawerRect(s)
    check(d.maxY == 982, "the drawer's top bar runs along the screen top, around the notch")
    let gap = BrowserDrawerGeometry.notchGap(in: d, s)
    check(gap?.lowerBound == 660 - d.minX - BrowserDrawerGeometry.notchPad, "the gap in drawer points, padded")
    let h = BrowserDrawerGeometry.handleRect(s)
    check(h.maxY == 950, "the handle cradles under the notch")
    check(h.width >= 192 + 2 * BrowserDrawerGeometry.notchPad, "and is wider than it")
}

func testNotchHiddenBehindMenuBar() {
    let plain = BrowserScreen(frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
                              visible: CGRect(x: 1512, y: 0, width: 2560, height: 1415), safeTop: 0,
                              auxLeft: nil, auxRight: nil)
    check(BrowserDrawerGeometry.notch(plain) == nil, "no notch on an external display")
    check(abs(BrowserDrawerGeometry.drawerRect(plain).midX - plain.frame.midX) < 0.5, "centered on its own screen")
}

func testDrawerTabsFlankNotch() {
    check(BrowserDrawerGeometry.leftTabs(count: 5) == 3, "the extra tab goes left")
    check(BrowserDrawerGeometry.leftTabs(count: 4) == 2, "even split")
    check(BrowserDrawerGeometry.leftTabs(count: 0) == 0, "none")
}

func testSplitPanes() {
    let content = CGRect(x: 0, y: 0, width: 1010, height: 600)
    let (a, b) = BrowserDrawerGeometry.splitPanes(content, ratio: 0.5)
    check(a.width == 500 && b.width == 500, "an even split, less the divider")
    check(b.minX - a.maxX == LCARSSpec.frameDivider, "the frame divider between")
    let (narrow, _) = BrowserDrawerGeometry.splitPanes(content, ratio: 0.05)
    check(narrow.width >= 250, "never thinner than a quarter")
}

func testPageGate() {
    check(!BrowserPageGate.canHost(open: false, libraryOut: false), "while the window is still growing, no page")
    check(!BrowserPageGate.canHost(open: true, libraryOut: true), "the Library over the page, no page")
    check(BrowserPageGate.canHost(open: true, libraryOut: false), "fully open and clear, the page attaches")
}

func testRailPanelPlacement() {
    let visible = CGRect(x: 0, y: 0, width: 1512, height: 950)
    let r = BrowserRailGeometry.panel(columnMaxX: 380, anchorY: 500, visible: visible, scale: 1)
    check(r.minX == 380 + LCARSSpec.bridgeGap, "a bridge from the column")
    check(r.minY >= visible.minY && r.maxY <= visible.maxY, "on screen")
    check(r.minY < 500 && r.maxY > 500, "level with the WEB row")
    check(r.maxX <= visible.maxX, "never past the screen edge")
    let low = BrowserRailGeometry.panel(columnMaxX: 380, anchorY: 20, visible: visible, scale: 1)
    check(low.minY == visible.minY, "kept on screen near the bottom")
    let roomy = CGRect(x: 0, y: 0, width: 2560, height: 1400)
    let full = BrowserRailGeometry.panel(columnMaxX: 380, anchorY: 700, visible: roomy, scale: 1)
    check(full.width == BrowserRailGeometry.size.width, "the fixed width when the screen has room")
    let scaled = BrowserRailGeometry.panel(columnMaxX: 380, anchorY: 700, visible: visible, scale: 1.5)
    check(scaled.maxX <= visible.maxX, "the scale can't push it off the screen either")
}

func testLauncherFindsItsTab() {
    let slack = BrowserTab(url: url("https://app.slack.com/client/T1"))
    let tabs = set(2).opening(slack)
    check(tabs.tab(onHostOf: url("https://app.slack.com")) == slack, "a launcher goes back to its tab")
    check(tabs.tab(onHostOf: url("https://www.example.com")) != nil, "www. doesn't matter")
    check(tabs.tab(onHostOf: url("https://gmail.com")) == nil, "another host opens a new tab")
}

func testRailPageClearsTheFrame() {
    let size = BrowserRailGeometry.size
    let page = BrowserRailGeometry.pageRect(frame: size)
    check(page.minX >= LCARSSpec.railFlyout + 8, "right of the rail")
    check(page.minY >= LCARSSpec.bar + BrowserRailGeometry.toolbarHeight, "under the top bar and toolbar")
    check(page.maxY <= size.height - LCARSSpec.bar, "above the bottom bar")
    check(page.maxX <= size.width, "inside the frame")
    check(page.width >= 900, "wide enough to use a web app")
    let bar = BrowserRailGeometry.toolbarRect(frame: size)
    check(bar.maxY < page.minY && bar.minX == page.minX, "the toolbar sits over the page, flush left")
}

func testDrawerPageBetweenTheRails() {
    let size = CGSize(width: 1200, height: 800)
    let page = BrowserDrawerGeometry.pageRect(frame: size)
    let rail = LCARSSpec.railFlyout
    check(page.minX >= rail + 8 && page.maxX <= size.width - rail - 8, "between both rails")
    check(abs((page.minX) - (size.width - page.maxX)) < 0.5, "centered")
    check(page.maxY <= size.height - LCARSSpec.bar, "above the bottom bar")
    let bar = BrowserDrawerGeometry.toolbarRect(frame: size)
    check(bar.maxY < page.minY && bar.width == page.width, "the toolbar over the page")
}

func testHandleText() {
    check(BrowserDrawerGeometry.handleTitle(tabs: 5, open: false) == "RR-01 BROWSER · 05 TABS ▾", "closed")
    check(BrowserDrawerGeometry.handleTitle(tabs: 0, open: true) == "RR-01 BROWSER ▴", "open, no tabs")
}

func testSafariUserAgent() {
    let expected = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/27.2 Safari/605.1.15"
    check(BrowserUserAgent.current == expected, "the installed Safari 27.2 token, not an embedded-browser UA")
    check(BrowserUserAgent.make(safariVersion: "18.6").contains("Version/18.6 Safari/605.1.15"), "one version constant")
}

func testPopupOpensInSameTabSet() {
    let opener = set(1)
    let id = opener.activeID!
    let popup = BrowserTab(url: url("https://github.com/login/oauth/authorize"))
    let opened = BrowserPopupRules.opened(popup, opener: id, in: opener)
    check(opened.tabs.count == 2 && opened.activeID == popup.id, "the popup is a new, selected tab")
    check(opened.tabs.first?.id == id, "its opener stays in the same tab set")
    check(BrowserPopupRules.opened(BrowserTab(url: nil), opener: id, in: set(BrowserTabSet.maxTabs)).tabs.count
          == BrowserTabSet.maxTabs, "the tab limit still applies")
}

func testPopupCloseReturnsToOpener() {
    let opener = set(2)
    let id = opener.activeID!
    let popup = BrowserTab(url: url("https://slack.com/oauth"))
    let opened = BrowserPopupRules.opened(popup, opener: id, in: opener)
    let other = opened.tabs[0].id
    let closed = BrowserPopupRules.closed(popup.id, opener: id, in: opened.activating(other))
    check(closed.activeID == id, "window.close shows the opener, even if another tab was selected")
    check(!closed.contains(popup.id), "the popup tab is gone")
}

func testPopupCloseWithoutOpenerUsesNeighbour() {
    let tabs = set(2)
    let popup = tabs.activeID!
    let closed = BrowserPopupRules.closed(popup, opener: UUID(), in: tabs)
    check(closed.activeID == tabs.tabs[0].id, "a missing opener falls back to the normal close rule")
}

private func scratch(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("rr-browser-\(name)-\(UUID().uuidString)")
}

func testBookmarksFallBackToConfig() {
    var config = BrowserConfig()
    config.quickLinks = [BrowserLink(label: "ONE", url: url("https://one.example"))]
    let file = BrowserBookmarksFile(url: scratch("missing").appendingPathComponent("bookmarks.json"))
    check(file.load(fallback: config) == BrowserBookmarks(config: config), "a missing file uses the browser config")
}

func testBookmarksRoundTripAndAdd() throws {
    let dir = scratch("roundtrip")
    let file = BrowserBookmarksFile(url: dir.appendingPathComponent("bookmarks.json"))
    var bookmarks = BrowserBookmarks(config: BrowserConfig())
    let originalQuickLinks = bookmarks.quickLinks
    bookmarks.add(BrowserTab(url: url("https://fleetdm.com/hosts"), title: "Hosts"))
    try file.save(bookmarks)
    let fileMode = (try? FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? NSNumber)?.intValue
    let directoryMode = (try? FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? NSNumber)?.intValue
    check(fileMode == 0o600 && directoryMode == 0o700, "bookmarks and their folder are private")
    let loaded = file.load(fallback: BrowserConfig())
    check(loaded.quickLinks == originalQuickLinks, "quick links are kept in bookmarks.json")
    check(loaded.library.first?.links.last == BrowserLink(label: "HOSTS", url: url("https://fleetdm.com/hosts")),
          "+ ADD THIS PAGE adds to the first Library group")
    let count = loaded.library.first?.links.count
    check(loaded.adding(BrowserTab(url: url("https://fleetdm.com/hosts"), title: "Again")).library.first?.links.count == count,
          "the same page isn't bookmarked twice")
    try? FileManager.default.removeItem(at: dir)
}

func testUnreadableBookmarksFallBack() throws {
    let dir = scratch("corrupt")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let location = dir.appendingPathComponent("bookmarks.json")
    try Data("not json".utf8).write(to: location)
    let file = BrowserBookmarksFile(url: location)
    check(file.load(fallback: BrowserConfig()) == BrowserBookmarks(config: BrowserConfig()), "bad JSON doesn't hide the config links")
    try? FileManager.default.removeItem(at: dir)
}

func testRailSessionRoundTrip() throws {
    let dir = scratch("session")
    let file = BrowserSessionFile(url: dir.appendingPathComponent("browser-tabs.json"))
    let base = set(3)
    let tabs = base.activating(base.tabs[1].id)
    try file.save(tabs)
    let loaded = file.load()
    check(loaded == tabs, "tab ids, URLs, titles and the selected tab survive relaunch")
    try? FileManager.default.removeItem(at: dir)
}

func testRailSessionDropsInvalidActiveTab() throws {
    let dir = scratch("session-active")
    let file = BrowserSessionFile(url: dir.appendingPathComponent("browser-tabs.json"))
    let tabs = set(2)
    try file.save(BrowserTabSet(tabs: tabs.tabs, activeID: UUID()))
    check(file.load().activeID == tabs.tabs[0].id, "an unknown saved selection falls back to the first tab")
    try? FileManager.default.removeItem(at: dir)
}

func testDownloadNeverOverwrites() {
    let dir = URL(fileURLWithPath: "/tmp/Downloads")
    let existing = ["report.pdf", "report-2.pdf", "archive.tar.gz"].map { dir.appendingPathComponent($0).path }
    let destination = BrowserDownload.destination(in: dir, suggestedFilename: "report.pdf") { existing.contains($0) }
    check(destination.lastPathComponent == "report-3.pdf", "a free suffix keeps every existing download")
    var inFlight: Set<String> = []
    let first = BrowserDownload.destination(in: dir, suggestedFilename: "same.txt") { inFlight.contains($0) }
    inFlight.insert(first.path)
    let second = BrowserDownload.destination(in: dir, suggestedFilename: "same.txt") { inFlight.contains($0) }
    check(second.lastPathComponent == "same-2.txt", "concurrent downloads reserve different names before either file exists")
    let nested = BrowserDownload.destination(in: dir, suggestedFilename: "../../unsafe.txt") { _ in false }
    check(nested.deletingLastPathComponent().path == dir.path && nested.lastPathComponent == "unsafe.txt", "a suggested path can't escape Downloads")
    let unnamed = BrowserDownload.destination(in: dir, suggestedFilename: "") { _ in false }
    check(unnamed.lastPathComponent == "download", "an empty name gets a safe default")
    check(BrowserDownload.isAttachment("attachment; filename=report.pdf"), "Content-Disposition attachment downloads")
    check(BrowserDownload.isAttachment("ATTACHMENT"), "header matching is case-insensitive")
    check(!BrowserDownload.isAttachment("inline; filename=report.pdf") && !BrowserDownload.isAttachment(nil),
          "ordinary pages aren't forced into downloads")
}

func testMediaCaptureOnlyAllowsWebOrigins() {
    check(BrowserMedia.allows(scheme: "https") && BrowserMedia.allows(scheme: "HTTP"), "http(s) reaches the macOS prompt")
    check(!BrowserMedia.allows(scheme: "file") && !BrowserMedia.allows(scheme: "about"), "other origins are denied")
}

func testBrowserDaxPromptIncludesPageContext() {
    let id = UUID()
    let prompt = BrowserDaxPrompt.make(tabID: id, url: url("https://example.com/docs"), title: "Docs", selectedText: "A selected sentence.")
    check(prompt.contains("https://example.com/docs") && prompt.contains("Docs"), "URL and title")
    check(prompt.contains(id.uuidString), "the initiating tab id lets Dax read the right page")
    check(prompt.contains("A selected sentence."), "selected text")
    check(prompt.contains("browser_list_tabs") && prompt.contains("browser_page_text"), "Dax can read the rest of the page")
}

func testQuickAccessShortcutMatchesMacOS() {
    let current = BrowserPasswordShortcut.quickAccess(macOSMajor: 27)
    check(current.keyCode == 42 && current.command && current.option && !current.shift, "macOS 27 uses option-command-backslash")
    let earlier = BrowserPasswordShortcut.quickAccess(macOSMajor: 26)
    check(earlier.keyCode == 49 && earlier.command && !earlier.option && earlier.shift, "macOS 26 uses shift-command-space")
}
