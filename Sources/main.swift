import AppKit
import Combine
import CoreText
import SwiftUI
import WebKit

/// Ready Room: a transparent LCARS panel pinned to the desktop, with a menu bar item for settings.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let model = Model()
    private lazy var audioControls = AudioControlsWindow(model: model)
    private let weatherAudio = WeatherAudioPlayer()
    private let weatherAlertFlyout = WeatherAlertFlyoutState()
    private lazy var weatherAlertSlot = WeatherAlertSlotWindow(model: model) { [weak self] in
        self?.weatherAlertFlyout.toggle()
    }
    private lazy var weatherAlertFlyoutWindow = WeatherAlertFlyoutWindow(
        model: model, state: weatherAlertFlyout, audio: weatherAudio, slot: weatherAlertSlot
    )
    private lazy var mediaTabs = MediaTabsWindow(model: model)
    private lazy var video = VideoWindow(model: model)
    private let plexLibrary = PlexLibraryModel()
    private let plexFlyout = PlexFlyoutState()
    private lazy var plexFlyoutWindow = PlexFlyoutWindow(model: model, library: plexLibrary, state: plexFlyout, tabs: mediaTabs)
    private let todoFlyout = TodoFlyoutState()
    private lazy var todoRows = TodoRowsWindow(model: model, flyout: todoFlyout)
    private lazy var todoFlyoutWindow = TodoFlyoutWindow(model: model, state: todoFlyout, rows: todoRows)
    private lazy var comms = CommsController(app: model, browser: browserStore)
    private lazy var browserStore: BrowserStore = {
        // The drawer's own cookies only when asked for; the stable identifier keeps them across launches.
        let drawer = BrowserDataStore.drawer(separate: model.cfg.browser.separateSession)
        return BrowserStore(engine: WebKitBrowserEngine(),
                            drawerEngine: drawer.map { WebKitBrowserEngine(dataStore: $0) },
                            config: { [weak self] in self?.model.cfg.browser ?? BrowserConfig() },
                            bookmarksFile: .standard, sessionFile: .standard)
    }()
    private lazy var browserRail = BrowserRailFlyout(model: model, store: browserStore)
    private lazy var browserDrawer = BrowserDrawer(model: model, store: browserStore)
    /// The drawer's key; id 2, apart from COMMS's hold-to-talk.
    private let browserHotkey = GlobalHotkey(id: 2)
    /// What the key was last registered from, and the config watch that re-registers it.
    private var browserHotkeyConfig: BrowserConfig?
    private var browserHotkeyWatch: AnyCancellable?
    private lazy var browserSlot = BrowserSlotWindow(model: model, store: browserStore, rail: browserRail.state) {
        [weak self] in self?.toggleWebRail()
    }
    private lazy var claudeAuthWindow = ClaudeAuthWindow()
    /// Links from outside, held until the windows exist: Ready Room can be the default browser.
    private var pendingLinks: [URL] = []
    private var launched = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerFonts()
        installEditMenu()
        ensureConfig()
        model.onLayoutChange = { [weak self] in self?.placeWindow() }
        makeWindow()
        makeStatusItem()
        model.start()
        launched = true
        if !pendingLinks.isEmpty {
            openLinks(pendingLinks)
            pendingLinks = []
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.placeWindow() }
        }
    }

    /// A link from another app: Ready Room is a browser too. Web pages and files open in the drawer; anything
    /// else is left to the app that owns its scheme.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard launched else {
            pendingLinks.append(contentsOf: urls)
            return
        }
        openLinks(urls)
    }

    private func openLinks(_ urls: [URL]) {
        let openable = urls.filter { url in
            guard let scheme = url.scheme?.lowercased() else { return false }
            return url.isFileURL || scheme == "http" || scheme == "https"
        }
        guard !openable.isEmpty else { return }
        for url in openable { browserStore.open(url, in: .drawer) }
        browserDrawer.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        weatherAudio.stop()
        comms.restoreMediaSync()
        model.todos.flush()
        comms.shutdown()
    }

    // MARK: Setup

    /// Ready Room has no menu bar of its own, so without this ⌘C, ⌘V and ⌘Z do nothing in the task fields.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(pasteRich(_:)), keyEquivalent: "v").target = self
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem(title: "Ready Room", action: nil, keyEquivalent: ""))
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    /// ⌘V: the first responder pastes as usual, but in the browser markdown first gets an HTML flavour,
    /// so a Google Doc pastes it formatted instead of as literal markers.
    @objc private func pasteRich(_ sender: Any?) {
        if let web = browserWebView() {
            BrowserPaste.paste(sender, in: web)
        } else {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: sender)
        }
    }

    /// The browser page in the responder chain, when the keys are in one.
    private func browserWebView() -> BrowserWebView? {
        var responder = NSApp.keyWindow?.firstResponder
        while let current = responder {
            if let web = current as? BrowserWebView { return web }
            responder = current.nextResponder
        }
        return nil
    }

    private func registerFonts() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// First launch: write the example config to ~/.config/ready-room/config.json.
    private func ensureConfig() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: AppConfig.url.path) else { return }
        try? fm.createDirectory(at: AppConfig.directory, withIntermediateDirectories: true)
        if let example = Bundle.main.url(forResource: "config.example", withExtension: "json") {
            try? fm.copyItem(at: example, to: AppConfig.url)
        }
        model.cfg = AppConfig.load()
    }

    private func makeWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        // Just above the wallpaper, below desktop icons and every normal window.
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        w.contentView = NSHostingView(rootView: ScaledRoot(model: model))
        window = w
        audioControls.host = w
        weatherAlertSlot.host = w
        weatherAlertFlyoutWindow.host = w
        weatherAlertSlot.onMove = { [weak self] in self?.weatherAlertFlyoutWindow.relayout() }
        weatherAudio.onAudioFocus = { [weak self] on in self?.comms.setAudioFocus(on, source: "weather") }
        weatherAudio.onWillStart = { [weak self] in self?.comms.yieldVoices() }
        comms.onVoiceStarts = { [weak self] in self?.weatherAudio.stop() }
        mediaTabs.host = w
        video.host = w
        plexFlyoutWindow.host = w
        mediaTabs.onDeck = { [weak self] in self?.plexFlyout.toggle() }
        mediaTabs.onMove = { [weak self] in self?.plexFlyoutWindow.relayout() }
        plexFlyoutWindow.onSelectItem = { [weak self] serverID, ratingKey in
            guard let self else { return }
            self.model.setMedia(.video)
            self.video.openPlexItem(serverID: serverID, ratingKey: ratingKey)
        }
        todoRows.host = w
        _ = todoFlyoutWindow
        browserSlot.host = w
        browserSlot.onMove = { [weak self] in self?.relayoutWebRail() }
        browserStore.onShowDrawer = { [weak self] in self?.browserDrawer.show() }
        LinkOpener.openInBrowser = { [weak self] url in
            guard let self, self.model.showBrowser else { return false }
            self.browserStore.open(url, in: .drawer)
            self.browserDrawer.show()
            return true
        }
        browserStore.onHideWindow = { [weak self] window in
            if window == .rail { self?.browserRail.hide() } else { self?.browserDrawer.retract() }
        }
        browserStore.onAskDax = { [weak self] tab, selection in
            self?.comms.sendText(BrowserDaxPrompt.make(tabID: tab.id, url: tab.url, title: tab.title, selectedText: selection))
        }
        // config.json is re-read by the model's tick; apply the drawer's key from the value handed over.
        browserHotkeyWatch = model.$cfg.map(\.browser).removeDuplicates().sink { [weak self] browser in
            DispatchQueue.main.async { self?.applyBrowserHotkey(browser) }
        }
        applyBrowserHotkey(model.cfg.browser)
        comms.onDuckVideo = { [weak self] on, factor in self?.video.setDucked(on, factor: factor) }
        comms.attach(host: w)
        placeWindow()
        w.orderFrontRegardless()
    }

    /// Full height between the menu bar and the bottom of the screen, offset by the config's margins.
    private func placeWindow() {
        guard let window else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let c = model.cfg
        let screen = screens[min(max(c.screen, 0), screens.count - 1)]
        let full = screen.frame
        let usableTop = screen.visibleFrame.maxY
        let height = max(200, usableTop - c.top - (full.minY + c.bottom))
        let frame = NSRect(x: full.minX + c.left, y: full.minY + c.bottom, width: c.width * c.scale, height: height)
        window.setFrame(frame, display: true)
        audioControls.place()
        weatherAlertSlot.place()
        weatherAlertFlyoutWindow.relayout()
        mediaTabs.place()
        video.place()
        plexFlyoutWindow.relayout()
        todoRows.place()
        browserSlot.place()
        browserDrawer.place()
        comms.place()
    }

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            if let image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Ready Room") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "LCARS"
            }
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        model.tick()
        let now = Date()

        if let cur = model.currentEvent {
            menu.addItem(disabled("Now: \(cur.title) · \(duration(cur.end.timeIntervalSince(now)).lowercased()) left"))
        } else if let next = model.nextEvent {
            menu.addItem(disabled("Next: \(next.title) · in \(duration(next.start.timeIntervalSince(now)).lowercased())"))
        }
        let joinTarget = model.joinable ?? model.timedEvents.first { $0.end > now && $0.link != nil }
        if let e = joinTarget, let url = e.link {
            let join = NSMenuItem(title: "Join \(e.title)", action: #selector(openLink(_:)), keyEquivalent: "")
            join.target = self
            join.representedObject = url
            menu.addItem(join)
        }
        menu.addItem(.separator())

        if model.cfg.atmosEnabled, let top = Weather.sortedAlerts(model.alerts).first {
            menu.addItem(action("Weather Bulletin: \(top.event)…", #selector(toggleWeatherBulletin)))
            menu.addItem(.separator())
        }

        if comms.enabled {
            let talk = action("Talk to \(model.cfg.dax.name.capitalized)", #selector(talkToDax))
            if let hint = comms.hotkeyDisplay { talk.title += "  (hold \(hint))" }
            menu.addItem(talk)
            menu.addItem(action("New Mission", #selector(newConversation)))
            addDaxChoices(to: menu)
            menu.addItem(.separator())
        }

        if model.showBrowser {
            menu.addItem(action("Web Rail", #selector(toggleWebRail)))
            let drawer = action("Browser Drawer", #selector(toggleBrowserDrawer))
            if let key = browserDrawer.state.hotkey { drawer.title += "  (\(key))" }
            menu.addItem(drawer)
            if isDefaultBrowser {
                let item = disabled("Default Browser")
                item.state = .on
                menu.addItem(item)
            } else {
                menu.addItem(action("Set as Default Browser…", #selector(setDefaultBrowser)))
            }
            menu.addItem(.separator())
        }

        if model.showTasks {
            menu.addItem(action("New Task…", #selector(newTask)))
            menu.addItem(action("Backlog", #selector(openBacklog)))
            menu.addItem(.separator())
        }

        if model.cfg.spotifyEnabled, model.spotifyRunning {
            addSpotifyItems(to: menu)
            menu.addItem(.separator())
        }

        let modes = [(MediaMode.audio, "Audio · Spotify"), (.video, "Video · Plex")].map { mode, title in
            choice(title, #selector(chooseMedia(_:)), mode.rawValue, on: model.cfg.media == mode)
        }
        menu.addItem(submenu("Media", modes + [.separator(), action("On Deck…", #selector(openOnDeck))]))

        let calItem = NSMenuItem(title: "Calendars", action: nil, keyEquivalent: "")
        calItem.submenu = calendarMenu()
        menu.addItem(calItem)

        let themeItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let themes = NSMenu()
        for name in Theme.names {
            let t = NSMenuItem(title: name.capitalized, action: #selector(chooseTheme(_:)), keyEquivalent: "")
            t.target = self
            t.representedObject = name
            t.state = model.theme.name == name ? .on : .off
            themes.addItem(t)
        }
        themeItem.submenu = themes
        menu.addItem(themeItem)

        let glassItem = NSMenuItem(title: "Glass", action: nil, keyEquivalent: "")
        let glassMenu = NSMenu()
        let glassOn = action("Glass Background", #selector(toggleGlass))
        glassOn.state = model.cfg.glass.on ? .on : .off
        glassMenu.addItem(glassOn)
        let tint = NSMenuItem()
        tint.view = GlassTintSlider(tint: model.cfg.glass.tint, enabled: model.cfg.glass.on) { [weak self] value, done in
            self?.setGlassTint(value, save: done)
        }
        glassMenu.addItem(tint)
        glassItem.submenu = glassMenu
        menu.addItem(glassItem)

        if model.cfg.claudeEnabled {
            menu.addItem(claudeMenu(now: now))
        }
        menu.addItem(.separator())
        menu.addItem(action("Open Config…", #selector(openConfig)))
        menu.addItem(action("Reload", #selector(reload)))
        if let err = model.cfg.loadError { menu.addItem(disabled("⚠︎ \(err.capitalized)")) }
        menu.addItem(.separator())
        menu.addItem(action("Quit Ready Room", #selector(quit)))
    }

    private func calendarMenu() -> NSMenu {
        let m = NSMenu()
        guard model.calendar.hasAccess else {
            m.addItem(action("Allow Calendar Access…", #selector(requestCalendarAccess)))
            return m
        }
        let hidden = model.calendar.hidden
        var lastSource = ""
        for cal in model.calendar.calendars() {
            if cal.source != lastSource {
                if !lastSource.isEmpty { m.addItem(.separator()) }
                m.addItem(disabled(cal.source))
                lastSource = cal.source
            }
            let item = NSMenuItem(title: cal.title, action: #selector(toggleCalendar(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = cal.id
            item.state = hidden.contains(cal.id) ? .off : .on
            item.image = dot(cal.color)
            item.indentationLevel = 1
            m.addItem(item)
        }
        m.addItem(.separator())
        m.addItem(action("Show All Calendars", #selector(showAllCalendars)))
        return m
    }

    /// "Dax Appears In" and "Visualizer", each a submenu with the current choice checked.
    private func addDaxChoices(to menu: NSMenu) {
        let dax = model.cfg.dax
        let displays = [(DaxDisplay.flyout, "Flyout"), (.panel, "Side Panel")].map { display, title in
            choice(title, #selector(chooseDisplay(_:)), display.rawValue, on: dax.display == display)
        }
        menu.addItem(submenu("\(dax.name.capitalized) Appears In", displays))
        let kinds = DaxVisualizerKind.allCases.map { kind in
            choice(kind.menuTitle, #selector(chooseVisualizer(_:)), kind.rawValue, on: dax.visualizer == kind)
        }
        let inFlyout = action("Show in Flyout Too", #selector(toggleVisualizerInFlyout))
        inFlyout.state = dax.visualizerInFlyout ? .on : .off
        menu.addItem(submenu("Visualizer", kinds + [.separator(), inFlyout]))
    }

    private func claudeMenu(now: Date) -> NSMenuItem {
        let m = NSMenu()
        for src in ClaudeSource.allCases {
            m.addItem(choice(src.menuTitle, #selector(chooseClaudeSource(_:)), src.rawValue, on: model.cfg.claudeSource == src))
        }
        m.addItem(.separator())

        switch model.cfg.claudeSource {
        case .web:
            addClaudeWebItems(to: m, now: now)
        case .oauth:
            if let exp = model.claudeTokenExpiry {
                m.addItem(disabled(exp > now
                    ? "Claude Code token valid until \(dow(exp)) \(clockText(exp, true))"
                    : "Claude Code token expired \(clockText(exp, true)) · use Claude Code to renew"))
            }
            if case .rateLimited? = model.usageError {
                m.addItem(disabled("Claude usage: endpoint busy, retrying at \(clockText(model.claudeNextAttempt, true))"))
            }
        }
        let item = NSMenuItem(title: "Claude", action: nil, keyEquivalent: "")
        item.submenu = m
        return item
    }

    private func addClaudeWebItems(to menu: NSMenu, now: Date) {
        menu.addItem(disabled(claudeWebStatusLine(now: now)))
        if case .cloudflareBlocked? = model.usageError {
            menu.addItem(action("Refresh Session…", #selector(refreshClaudeSession)))
        }
        menu.addItem(action(model.claudeAuth.isSignedIn ? "Sign In Again…" : "Sign In to claude.ai…",
                            #selector(signInClaude)))
        menu.addItem(action("Paste Session Key…", #selector(pasteClaudeSessionKey)))

        if model.claudeOrganizations.count > 1 {
            menu.addItem(.separator())
            menu.addItem(disabled("Organization"))
            for org in model.claudeOrganizations {
                let label = org.name.isEmpty ? org.uuid : org.name
                menu.addItem(choice(label, #selector(chooseClaudeOrg(_:)), org.uuid,
                                    on: model.claudeAuth.organizationId == org.uuid))
            }
        }
        if model.claudeAuth.isSignedIn {
            menu.addItem(.separator())
            menu.addItem(action("Sign Out", #selector(signOutClaude)))
        }
    }

    private func claudeWebStatusLine(now: Date) -> String {
        switch model.usageError {
        case .cloudflareBlocked?:
            return "Cloudflare check · retrying at \(clockText(model.claudeNextAttempt, true))"
        case .rateLimited?:
            return "Usage endpoint busy · retrying at \(clockText(model.claudeNextAttempt, true))"
        case .unauthorized?:
            return "Session expired · sign in again"
        default:
            break
        }
        guard model.claudeAuth.isSignedIn else { return "Not signed in to claude.ai" }
        let org = model.claudeAuth.organizationName ?? ""
        if let exp = model.claudeAuth.expiresAt {
            if exp > now {
                let until: String
                if exp.timeIntervalSince(now) > 6 * 86_400 {
                    let p = parts(exp)
                    until = "\(MON[max(0, min(11, (p.month ?? 1) - 1))]) \(p.day ?? 1)"
                } else {
                    until = "\(dow(exp)) \(clockText(exp, true))"
                }
                return org.isEmpty ? "Signed in · valid until \(until)" : "\(org) · valid until \(until)"
            }
            return org.isEmpty ? "Session cookie expired" : "\(org) · session cookie expired"
        }
        return org.isEmpty ? "Signed in to claude.ai" : "Organization: \(org)"
    }

    private func choice(_ title: String, _ selector: Selector, _ value: String, on: Bool) -> NSMenuItem {
        let item = action(title, selector)
        item.representedObject = value
        item.state = on ? .on : .off
        return item
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        items.forEach(sub.addItem)
        item.submenu = sub
        return item
    }

    private func addSpotifyItems(to menu: NSMenu) {
        let track = model.spotify
        if let s = track, s.state != .stopped, !s.title.isEmpty {
            menu.addItem(disabled(s.artist.isEmpty ? s.title : "\(s.title) — \(s.artist)"))
        } else {
            menu.addItem(disabled("Spotify"))
        }
        let playing = track?.state == .playing
        menu.addItem(spotifyItem(playing ? "Pause" : "Play", .playPause, symbol: playing ? "pause.fill" : "play.fill"))
        menu.addItem(spotifyItem("Next Track", .next, symbol: "forward.fill"))
        menu.addItem(spotifyItem("Previous Track", .previous, symbol: "backward.fill"))
        if model.spotifyError == .notAuthorized {
            menu.addItem(disabled("Ready Room isn't allowed to control Spotify"))
            menu.addItem(action("Open Automation Settings…", #selector(openAutomationSettings)))
        }
    }

    private func spotifyItem(_ title: String, _ command: SpotifyCommand, symbol: String) -> NSMenuItem {
        let item = action(title, #selector(sendSpotify(_:)))
        item.representedObject = command.rawValue
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    private func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }

    // MARK: Actions

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func sendSpotify(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let command = SpotifyCommand(rawValue: raw) else { return }
        model.spotifyCommand(command)
    }

    @objc private func openAutomationSettings() {
        if let url = SpotifyClient.automationSettings { NSWorkspace.shared.open(url) }
    }

    @objc private func toggleCalendar(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.calendar.toggle(id)
        model.reloadEvents()
    }

    @objc private func showAllCalendars() {
        model.calendar.hidden = []
        model.reloadEvents()
    }

    @objc private func requestCalendarAccess() {
        if model.calendar.status == .notDetermined {
            Task {
                _ = await model.calendar.requestAccess()
                model.reloadEvents()
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        AppConfig.setTheme(name)
        model.tick()
    }

    @objc private func toggleGlass() {
        AppConfig.setGlass(on: !model.cfg.glass.on)
        model.tick()
        redrawNow()
    }

    /// Tints the glass live while the slider moves; writes config.json when it's let go.
    private func setGlassTint(_ value: Double, save: Bool) {
        var cfg = model.cfg
        cfg.glass = GlassStyle(on: cfg.glass.on, tint: value)
        model.cfg = cfg
        if save {
            AppConfig.setGlassTint(cfg.glass.tint)
            model.tick()
        }
        redrawNow()
    }

    /// SwiftUI holds its updates while a menu is open, so the slider would only show on the next 15-second tick.
    /// Lay out and draw every visible window now instead.
    private func redrawNow() {
        for w in NSApp.windows where w.isVisible {
            w.contentView?.needsLayout = true
            w.contentView?.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
        }
        CATransaction.flush()
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let display = DaxDisplay(rawValue: raw) else { return }
        AppConfig.setDax("display", "\"\(display.rawValue)\"")
        model.tick()
    }

    @objc private func chooseMedia(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = MediaMode(rawValue: raw) else { return }
        model.setMedia(mode)
    }

    @objc private func chooseVisualizer(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = DaxVisualizerKind(rawValue: raw) else { return }
        AppConfig.setDax("visualizer", "\"\(kind.rawValue)\"")
        model.tick()
    }

    @objc private func toggleVisualizerInFlyout() {
        AppConfig.setDax("visualizerInFlyout", model.cfg.dax.visualizerInFlyout ? "false" : "true")
        model.tick()
    }

    @objc private func talkToDax() { comms.comms.toggle() }
    @objc private func newConversation() { comms.comms.newConversation() }
    @objc private func newTask() { todoFlyout.open(.new) }

    /// The WEB pill and the menu: the web rail out, or back in.
    @objc private func toggleWebRail() {
        guard let y = browserSlot.anchorY, let screen = browserSlot.screen else { return }
        browserRail.toggle(anchorY: y, on: screen)
    }

    @objc private func toggleBrowserDrawer() { browserDrawer.toggle() }

    /// Whether macOS would send web links to Ready Room already.
    private var isDefaultBrowser: Bool {
        guard let probe = URL(string: "https://fleetdm.com"),
              let handler = NSWorkspace.shared.urlForApplication(toOpen: probe) else { return false }
        return handler.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    /// Asks macOS to make Ready Room the default browser. The system asks first, and can refuse a build it
    /// doesn't trust, so a failure points at System Settings.
    @objc private func setDefaultBrowser() {
        let app = Bundle.main.bundleURL
        Task { @MainActor in
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http")
                // The second scheme can hit a Launch Services rate limit when it follows too closely.
                try await Task.sleep(nanoseconds: 1_000_000_000)
                do {
                    try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https")
                } catch {
                    // One browser setting covers both schemes: https may already be Ready Room.
                    if !isDefaultBrowser { throw error }
                }
            } catch {
                defaultBrowserFailed(error)
            }
        }
    }

    private func defaultBrowserFailed(_ error: Error) {
        NSLog("Ready Room: couldn't become the default browser: %@", error.localizedDescription)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Couldn't set Ready Room as the default browser"
        alert.informativeText = "macOS can refuse to switch for an app it doesn't trust. You can pick it in "
            + "System Settings › Desktop & Dock › Default web browser.\n\n\(error.localizedDescription)"
        alert.runModal()
    }

    /// ⌃⌥B (browser.hotkey) drops or retracts the drawer from anywhere. A config change that touches the key
    /// or WEB's enabled state re-registers or releases it, without a relaunch.
    private func applyBrowserHotkey(_ browser: BrowserConfig) {
        let change = BrowserHotkey.change(from: browserHotkeyConfig, to: browser, registered: browserHotkey.spec)
        browserHotkeyConfig = browser
        switch change {
        case .keep:
            return
        case .unregister:
            browserHotkey.unregister()
            browserDrawer.state.hotkey = nil
        case .register(let spec):
            browserHotkey.onPress = { [weak self] in self?.browserDrawer.toggle() }
            browserDrawer.state.hotkey = browserHotkey.register(spec) ? spec.display : nil
        }
    }

    private func relayoutWebRail() {
        guard browserRail.isOpen, let y = browserSlot.anchorY, let screen = browserSlot.screen else { return }
        browserRail.relayout(anchorY: y, on: screen)
    }
    @objc private func openBacklog() { todoFlyout.open(.backlog) }
    @objc private func openOnDeck() { plexFlyout.toggle() }
    @objc private func toggleWeatherBulletin() { weatherAlertFlyout.toggle() }

    @objc private func openConfig() {
        let url = AppConfig.url
        if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func reload() {
        model.refreshAll()
        placeWindow()
    }

    @objc private func chooseClaudeSource(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let source = ClaudeSource(rawValue: raw) else { return }
        model.setClaudeSource(source)
    }

    @objc private func signInClaude() {
        let clearExisting = model.claudeAuth.isSignedIn || model.claudeAuth.signedOut || model.usageError == .unauthorized
        claudeAuthWindow.openSignIn(clearExisting: clearExisting) { [weak self] key, expiresAt, cookies in
            guard let self else { return }
            Task { @MainActor in
                if let err = await self.model.completeClaudeWebSignIn(sessionKey: key, expiresAt: expiresAt, cookies: cookies) {
                    self.showClaudeAlert(title: "Could Not Connect to claude.ai", message: self.claudeErrorMessage(err))
                }
            }
        }
    }

    @objc private func refreshClaudeSession() {
        claudeAuthWindow.openRefreshClearance { [weak self] _ in
            self?.model.refreshClaudeAfterClearance()
        }
    }

    @objc private func pasteClaudeSessionKey() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Paste claude.ai Session Key"
        alert.informativeText = "Copy the sessionKey cookie value from claude.ai in your browser's DevTools."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.placeholderString = "sk-ant-sid01-..."
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let validated: String
        do {
            validated = try ClaudeSessionKey.validate(field.stringValue)
        } catch {
            showClaudeAlert(title: "Invalid Session Key", message: error.localizedDescription)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cookies = await ClaudeCookieBridge.allCookies()
            if let err = await self.model.completeClaudeWebSignIn(sessionKey: validated, expiresAt: nil, cookies: cookies) {
                self.showClaudeAlert(title: "Could Not Connect to claude.ai", message: self.claudeErrorMessage(err))
            }
        }
    }

    @objc private func chooseClaudeOrg(_ sender: NSMenuItem) {
        guard let orgID = sender.representedObject as? String else { return }
        model.selectClaudeOrganization(orgID)
    }

    @objc private func signOutClaude() {
        model.signOutClaude()
    }

    private func showClaudeAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func claudeErrorMessage(_ err: ClaudeLinkError) -> String {
        switch err {
        case .unauthorized:
            return "claude.ai rejected the session key. Check that you are signed into an active account and try again."
        case .cloudflareBlocked:
            return "claude.ai returned a Cloudflare security check. Use Sign In to claude.ai… or Refresh Session… to complete the check."
        case .rateLimited:
            return "claude.ai rate-limited the request. Wait a few minutes and try again."
        case .noOrganization:
            return "No claude.ai organization was found for this account."
        case .http(let code):
            return "claude.ai returned HTTP \(code)."
        case .offline:
            return "Could not reach claude.ai."
        case .notSignedIn, .noToken, .denied, .expired:
            return "Sign in to claude.ai and try again."
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
