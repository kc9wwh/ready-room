import AppKit
import SwiftUI

/// Offline renders of the browser chrome (the web rail and the top drawer) over a stand-in wallpaper. The
/// placeholder engine draws every page, so nothing loads from the network, and config comes from defaults, so
/// no user file is read or written.

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("ready-room-browser-\(getpid())",
                                                                           isDirectory: true)

@MainActor
func demoModel() -> Model {
    let m = Model(todoFile: TodoFile(url: scratch.appendingPathComponent("tasks.json")))
    var cfg = AppConfig()
    cfg.glass = GlassStyle(on: true, tint: GlassStyle.defaultTint)
    m.cfg = cfg
    return m
}

@MainActor
func demoStore(_ window: BrowserWindowKind, titles: [(String, String)], active: Int) -> BrowserStore {
    let engine = PlaceholderBrowserEngine()
    let store = BrowserStore(engine: engine, config: { BrowserConfig() })
    for (url, _) in titles { store.open(URL(string: url), in: window) }
    for (tab, (url, title)) in zip(store.tabs(window).tabs, titles) { engine.onChange?(tab.id, URL(string: url), title) }
    let tabs = store.tabs(window).tabs
    if tabs.indices.contains(active) { store.activate(tabs[active].id, in: window) }
    return store
}

let railTabs = [("https://fleetdm.com/hosts", "Hosts"), ("https://github.com/pulls", "PRs"),
                ("https://mail.google.com", "Inbox"), ("https://app.slack.com", "Slack")]
let drawerTabs = [("https://fleetdm.com/hosts", "Fleet · Hosts"), ("https://github.com/pulls", "GitHub · PRs"),
                  ("https://mail.google.com", "Gmail"), ("https://calendar.google.com", "Calendar"),
                  ("https://app.slack.com", "Slack")]

/// A stand-in desktop: dusk blues.
let wallpaper = LinearGradient(colors: [Color(hex: "#101828"), Color(hex: "#2A4A5C")], startPoint: .topLeading,
                               endPoint: .bottomTrailing)

/// The WEB row at the column's edge, and the rail grown out of it.
struct RailScene: View {
    static let size = CGSize(width: 980, height: 860)
    static let rowWidth: CGFloat = 300
    let model: Model
    let store: BrowserStore
    let state: BrowserRailState
    var layer = GlassLayer.content

    var body: some View {
        ZStack(alignment: .topLeading) {
            if layer == .underlay { wallpaper }
            if layer != .underlay {
                BrowserRow(model: model, store: store, rail: state) {}
                    .frame(width: Self.rowWidth - 24, height: BrowserSectionMetrics.height)
                    .offset(x: 24, y: state.anchorY - BrowserSectionMetrics.height / 2)
            }
            BrowserRailRoot(model: model, store: store, state: state, layer: layer)
                .frame(width: Self.size.width - Self.rowWidth, height: Self.size.height)
                .offset(x: Self.rowWidth)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
func renderRep(_ view: some View, size: CGSize, scale: CGFloat) -> NSBitmapImageRep {
    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    for _ in 0..<3 {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                     pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                     bitsPerPixel: 0) else { fatalError("render failed") }
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    return rep
}

/// Draws `top` over `base`, like a flyout's content window over its glass underlay.
@MainActor
func renderComposite(base: some View, top: some View, size: CGSize, to path: String) {
    let scale: CGFloat = 2
    guard let b = renderRep(base, size: size, scale: scale).cgImage,
          let t = renderRep(top, size: size, scale: scale).cgImage,
          let ctx = CGContext(data: nil, width: b.width, height: b.height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("composite failed") }
    let rect = CGRect(x: 0, y: 0, width: b.width, height: b.height)
    ctx.draw(b, in: rect)
    ctx.draw(t, in: rect)
    guard let image = ctx.makeImage() else { fatalError("composite failed") }
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
}

@MainActor
func renderRail(_ name: String, library: Bool, out: String) {
    let model = demoModel()
    let store = demoStore(.rail, titles: railTabs, active: 3)
    if library { store.library = .rail }
    let state = BrowserRailState()
    state.phase = .open
    state.pageReady = true
    let r = BrowserRailGeometry.size
    state.panelRect = CGRect(x: LCARSSpec.bridgeGap, y: 40, width: r.width, height: r.height)
    state.anchorY = 360
    renderComposite(base: RailScene(model: model, store: store, state: state, layer: .underlay),
                    top: RailScene(model: model, store: store, state: state), size: RailScene.size,
                    to: "\(out)/browser-\(name).png")
}

MainActor.assumeIsolated {
    let fonts = CommandLine.arguments[1]
    let out = CommandLine.arguments[2]
    for f in try! FileManager.default.contentsOfDirectory(atPath: fonts) where f.hasSuffix(".ttf") {
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: fonts + "/" + f) as CFURL, .process, nil)
    }
    try! FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    renderRail("rail", library: false, out: out)
    renderRail("rail-library", library: true, out: out)
    renderDrawerScenes(out: out)
    try? FileManager.default.removeItem(at: scratch)
}
