import AppKit
import CoreText
import SwiftUI

/// Offline render of the panel with invented demo data, for promo images.

/// Demo tasks, written to a scratch file so the render never reads or writes your real tasks.json.
func demoTasksFile() -> TodoFile {
    func task(_ n: Int, _ title: String, _ priority: String, _ due: String?, pinned: Bool, notes: String = "",
              done: Bool = false) -> [String: Any] {
        ["id": String(format: "%08X-3B4D-4E5F-8A7B-1C2D3E4F5A6B", 0x7C1E0000 + n * 0x1111), "title": title, "notes": notes,
         "priority": priority, "due": due ?? NSNull(), "pinned": pinned, "done": done,
         "created": "2026-12-0\(1 + n % 3)T15:00:00Z", "completed": done ? "2026-12-03T15:00:00Z" : NSNull()]
    }
    let tasks = [
        task(0, "Send Acme renewal proposal", "high", "2026-12-04", pinned: true,
             notes: "Pricing approved by finance.\nAttach the usage summary and the Q1 roadmap one-pager."),
        task(1, "Finalize Q1 roadmap", "high", "2026-12-05", pinned: true),
        task(2, "Review platform RFC", "medium", "2026-12-08", pinned: true),
        task(3, "Book flights for offsite", "low", "2026-12-03", pinned: true),
        task(4, "Renew passport", "none", nil, pinned: true),
        task(5, "Clean up old feature flags", "low", nil, pinned: false),
        task(6, "Read the release retro notes", "none", "2026-12-11", pinned: false),
        task(7, "File umbrella bug report", "high", "2026-12-02", pinned: false, done: true),
        task(8, "Prep Initech QBR", "medium", "2026-12-01", pinned: false, done: true),
    ]
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ready-room-promo-\(getpid())/tasks.json")
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! JSONSerialization.data(withJSONObject: ["version": 1, "tasks": tasks]).write(to: url)
    return TodoFile(url: url)
}

/// A still spectrum: strong lows tailing off, with peak caps a little above.
func demoSpectrum() -> SpectrumFrame {
    let n = SpectrumAnalyzer.bandCount
    let levels: [Float] = (0..<n).map { i in
        let x = Float(i) / Float(n - 1)
        let base = 0.82 - 0.55 * x
        let wobble = 0.16 * sin(Float(i) * 1.7) + 0.08 * cos(Float(i) * 0.6)
        return max(0.08, min(0.95, base + wobble))
    }
    return SpectrumFrame(levels: levels, peaks: levels.map { min(1, $0 + 0.12) })
}

@MainActor
func demoModel() -> Model {
    let m = Model(todoFile: demoTasksFile())
    var cfg = AppConfig()
    cfg.registry = "NX-76884"
    cfg.claudeEnabled = true
    cfg.antigravityEnabled = true
    cfg.spotifyEnabled = true
    cfg.spotifyAnalyzer = true
    cfg.tasksEnabled = true
    m.cfg = cfg
    let cal = Calendar.current
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 14, minute: 22))!
    m.now = now
    m.calendarStatus = .fullAccess

    func at(_ dayOff: Int, _ h: Int, _ min: Int = 0) -> Date {
        let d = cal.date(byAdding: .day, value: dayOff, to: cal.startOfDay(for: now))!
        return cal.date(bySettingHour: h, minute: min, second: 0, of: d)!
    }
    var n = 0
    func ev(_ title: String, _ day: Int, _ sh: Int, _ sm: Int, _ eh: Int, _ em: Int, allDay: Bool = false) -> AgendaEvent {
        n += 1
        let s = allDay ? at(day, 0) : at(day, sh, sm)
        let e = allDay ? at(day + 1, 0) : at(day, eh, em)
        return AgendaEvent(id: "\(n)", title: title, start: s, end: e, allDay: allDay, calendarTitle: "Demo", rsvp: .accepted, link: nil)
    }
    m.events = [
        ev("Deep work: roadmap draft", 0, 13, 30, 15, 30),
        ev("🚀 Launch readiness review", 0, 16, 0, 16, 45),
        ev("👨‍👩‍👧 Family dinner", 0, 18, 0, 19, 30),
        ev("🎲 Board game night", 0, 19, 30, 22, 0),
        ev("🥾 Trail hike", 1, 9, 0, 11, 30),
        ev("Farmers market", 1, 12, 0, 13, 0),
        ev("🎬 Movie night", 1, 19, 0, 21, 30),
        ev("Quarterly planning week", 3, 0, 0, 0, 0, allDay: true),
        ev("☕ Morning focus block", 3, 8, 0, 9, 0),
        ev("💌 Inbox zero", 3, 9, 0, 9, 30),
        ev("Team standup", 3, 9, 30, 9, 45),
        ev("🛠️ Platform sync", 3, 10, 0, 10, 30),
        ev("Customer call: Acme Corp", 3, 11, 0, 11, 30),
        ev("🍱 Lunch", 3, 12, 0, 13, 0),
        ev("1:1 with Sam", 3, 13, 30, 14, 0),
        ev("✨ Design critique", 3, 15, 0, 15, 30),
        ev("🏃 Run club", 3, 17, 30, 18, 30),
        ev("🐕 Dog to daycare", 4, 7, 30, 8, 0),
        ev("☕ Morning focus block", 4, 8, 0, 9, 0),
        ev("Team standup", 4, 9, 30, 9, 45),
        ev("Customer call: Northwind", 4, 10, 0, 10, 30),
        ev("🍱 Lunch", 4, 12, 0, 13, 0),
        ev("Office hours", 4, 13, 0, 14, 0),
        ev("Customer call: Pinecrest", 4, 14, 0, 14, 30),
        ev("▶️ Product demo", 4, 15, 0, 15, 30),
        ev("Release retro", 4, 16, 0, 16, 30),
    ]

    let codes = [3, 3, 61, 3, 2, 0, 3, 71]
    let days = (0..<8).map { i in
        DayForecast(at: at(i, 0), code: codes[i], hi: [47, 44, 42, 40, 45, 48, 43, 38][i], lo: [42, 33, 30, 25, 31, 34, 29, 24][i],
                    pop: i == 0 ? 100 : 20, rain: 0.53, gust: 16)
    }
    let hours = (15...20).enumerated().map { i, h in
        HourForecast(at: at(0, h), temp: [44, 44, 43, 43, 42, 41][i], code: i < 3 ? 61 : 3, pop: 80, isDay: h < 17)
    }
    m.forecast = Forecast(hours: hours, days: days, code: 3, isDay: true, temp: 45, feels: 41, humidity: 99, wind: 0, windDir: 180, gust: 16)

    m.usage = ClaudeUsage(session: UsageWindow(utilization: 43, resetsAt: now.addingTimeInterval(2 * 3600 + 7 * 60)),
                          weekly: UsageWindow(utilization: 57, resetsAt: at(5, 1)), fetchedAt: now)
    m.antigravity = AntigravityUsage(groups: [
        QuotaGroup(name: "GEMINI",
                   session: QuotaWindow(used: 30, resetsAt: now.addingTimeInterval(3600 * 2.5), length: 5 * 3600),
                   weekly: QuotaWindow(used: 31, resetsAt: at(4, 12), length: 7 * 86400)),
        QuotaGroup(name: "CLAUDE-GPT",
                   session: QuotaWindow(used: 0, resetsAt: nil, length: 5 * 3600),
                   weekly: QuotaWindow(used: 0, resetsAt: nil, length: 7 * 86400)),
    ], fetchedAt: now)

    // Model.start() never runs here, so nothing taps Spotify's audio; the analyzer just shows a still frame.
    m.spotifyRunning = true
    m.spotify = SpotifyTrack(state: .playing, title: "Holodeck Nocturne", artist: "The Warp Field",
                             album: "Subspace Frequencies", length: 245, position: 92, readAt: Date())
    m.spectrum.showStill(demoSpectrum())
    return m
}

/// The panel plus what its click-taking windows draw over it (the TASKS rows and the audio buttons),
/// and optionally a task's detail panel grown out to the right of its row.
struct DemoPanel: View {
    let model: Model
    let flyout: TodoFlyoutState
    var height: CGFloat
    var showDetail = false
    /// The whole TASKS flyout as `flyout` lays it out: the backlog, and a task beside it.
    var showBacklog = false

    static let panelWidth: CGFloat = 360
    static var width: CGFloat { panelWidth + FlyoutWindow.connector + TodoGeometry.detailSize.width }
    static var backlogWidth: CGFloat {
        panelWidth + 2 * FlyoutWindow.connector + TodoGeometry.backlogWidth + TodoGeometry.detailSize.width + 16
    }

    var body: some View {
        RootView(model: model)
            .frame(width: Self.panelWidth, height: height, alignment: .top)
            .onPreferenceChange(TodoSlotFrame.self) { slot in
                if showBacklog, let slot { placeBacklog(slot) }
            }
            .overlayPreferenceValue(TodoSlotFrame.self, alignment: .topLeading) { slot in
                ZStack(alignment: .topLeading) {
                    Color.clear
                    if let slot {
                        TodoRows(model: model, store: model.todos, flyout: flyout)
                            .frame(width: slot.width, height: slot.height)
                            .offset(x: slot.minX, y: slot.minY)
                        if showDetail { detail(slot) }
                        if showBacklog {
                            ZStack(alignment: .topLeading) {
                                TodoFlyoutRoot(model: model, store: model.todos, state: flyout)
                                DemoCascade(model: model, height: height, flyout: flyout)
                            }
                            .frame(width: Self.backlogWidth - slot.maxX, height: height)
                            .offset(x: slot.maxX)
                        }
                    }
                }
            }
            .overlayPreferenceValue(AudioControlsFrame.self, alignment: .topLeading) { frame in
                if let frame {
                    AudioControls(model: model).offset(x: frame.minX, y: frame.minY)
                }
            }
            .frame(width: showBacklog ? Self.backlogWidth : showDetail ? Self.width : Self.panelWidth,
                   height: height, alignment: .topLeading)
    }

    /// What TodoFlyoutWindow.relayout does on screen: the backlog sits on the TASKS header's bottom edge
    /// and grows up, its bridge at the header's middle. Flyout coordinates start at the rows' right edge.
    private func placeBacklog(_ slot: CGRect) {
        let rows = model.todos.list.backlog(flyout.filter, sort: flyout.sort, ascending: flyout.ascending)
        let h = TodoBacklogLayout.height(rows)
        let bottom = slot.minY + TodoMetrics.headerHeight + 6
        flyout.scale = 1
        flyout.anchorY = slot.minY + TodoMetrics.headerHeight / 2
        flyout.panelRect = CGRect(x: FlyoutWindow.connector, y: max(0, bottom - h), width: TodoGeometry.backlogWidth,
                                  height: min(h, bottom))
    }

    private func detail(_ slot: CGRect) -> some View {
        let anchorY = slot.minY + TodoMetrics.rowCenter(0)
        let size = TodoGeometry.detailSize
        let r = TodoGeometry.detailRect(anchorY: anchorY, x: slot.maxX + FlyoutWindow.connector, size: size,
                                        bounds: CGRect(x: 0, y: 0, width: Self.width, height: height))
        return TodoDetailPane(model: model, store: model.todos, state: flyout, cascade: false,
                              arm: TodoArm(y: anchorY - r.minY, length: r.minX - slot.maxX))
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .environment(\.colorScheme, .dark)
    }
}

/// The task opened beside the backlog, where TodoFlyoutRoot puts it. The flyout itself brings it in with a
/// transition, which an offscreen window never finishes, so the render draws it here instead and the
/// flyout draws only the backlog (`drawn` is `.backlog` while `target` is the task).
struct DemoCascade: View {
    let model: Model
    let height: CGFloat
    @ObservedObject var flyout: TodoFlyoutState

    var body: some View {
        let r = flyout.panelRect
        let size = TodoGeometry.detailSize
        let rowY = flyout.cascadeY ?? r.midY
        let rect = TodoGeometry.detailRect(anchorY: rowY, x: r.maxX + FlyoutWindow.connector, size: size,
                                           bounds: CGRect(x: 0, y: 0, width: .greatestFiniteMagnitude, height: height))
        let lead = rect.minX - r.maxX + TodoBacklogLayout.connectorOverlap
        TodoDetailPane(model: model, store: model.todos, state: flyout, cascade: true,
                       arm: TodoArm(y: rowY - rect.minY, length: lead))
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .environment(\.colorScheme, .dark)
    }
}

/// The flyout as it looks with the top task open.
@MainActor
func demoFlyout(_ m: Model) -> TodoFlyoutState {
    let f = TodoFlyoutState()
    if let top = m.todos.list.panel.first {
        f.target = .detail(top.id)
        f.drawn = .detail(top.id)
        f.phase = .open
        f.editor = TodoEditor(store: m.todos, item: top)
    }
    return f
}

/// The backlog open from the TASKS header, with the top task opened beside it.
@MainActor
func demoBacklogFlyout(_ m: Model) -> TodoFlyoutState {
    let f = demoFlyout(m)
    if let top = m.todos.list.panel.first {
        f.target = .backlogDetail(top.id)
        f.drawn = .backlog
    }
    return f
}

struct Banner: View {
    let model: Model
    let flyout: TodoFlyoutState

    static let panelHeight: CGFloat = 870
    static let panelScale: CGFloat = 0.69

    var body: some View {
        let t = model.theme
        ZStack(alignment: .topLeading) {
            Color.black
            HStack(alignment: .top, spacing: 44) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        Capsule().fill(t("warn")).frame(width: 90, height: 22)
                        Rectangle().fill(t("warn")).frame(width: 150, height: 22)
                        Rectangle().fill(t("railCore")).frame(width: 60, height: 22)
                        Rectangle().fill(t("cap")).frame(width: 110, height: 22)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 11, topTrailingRadius: 11))
                    }
                    Text("READY ROOM").font(lfont(112, 700)).tracking(4).foregroundColor(t("warn"))
                    Text("THE CAPTAIN'S MORNING BRIEFING FOR YOUR MAC").font(lfont(27)).tracking(2.2).foregroundColor(t("text"))
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(["TIME & NEXT ENGAGEMENT", "WEATHER & ALERTS", "CLAUDE & ANTIGRAVITY USAGE", "A WEEK OF CALENDAR",
                                 "YOUR TOP FIVE TASKS", "SPOTIFY & SPECTRUM"], id: \.self) { s in
                            HStack(spacing: 12) {
                                Capsule().fill(t("railCore")).frame(width: 34, height: 16)
                                Text(s).font(lfont(21)).tracking(1.5).foregroundColor(t("dim"))
                            }
                        }
                    }.padding(.top, 14)
                    Spacer()
                    Text("NATIVE SWIFTUI · MACOS 14+ · NO THIRD-PARTY CODE").font(lfont(17)).tracking(2).foregroundColor(t("accent"))
                }
                .padding(.top, 52).padding(.bottom, 44)
                DemoPanel(model: model, flyout: flyout, height: Self.panelHeight, showDetail: true)
                    .scaleEffect(Self.panelScale, anchor: .topLeading)
                    .frame(width: DemoPanel.width * Self.panelScale, height: Self.panelHeight * Self.panelScale, alignment: .topLeading)
                    .padding(.top, 18)
            }
            .padding(.leading, 64)
        }
    }
}

/// Draws through a real (offscreen, never shown) window rather than ImageRenderer, which can't draw the
/// AppKit-backed text fields and date picker in a task's detail panel.
@MainActor
func render(_ view: some View, width: CGFloat, height: CGFloat, scale: CGFloat, to path: String, settle: Int = 3) {
    let size = CGSize(width: width, height: height)
    let host = NSHostingView(rootView: view.frame(width: width, height: height))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    // Let layout settle: the TASKS rows and audio buttons are placed from preferences the first pass reports.
    // The flyout animates into place, so its renders wait longer (`settle` tenths of a second).
    for _ in 0..<settle {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        print("render failed: \(path)"); exit(1)
    }
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
}

MainActor.assumeIsolated {
    let fonts = CommandLine.arguments[1]
    let out = CommandLine.arguments[2]
    for f in try! FileManager.default.contentsOfDirectory(atPath: fonts) where f.hasSuffix(".ttf") {
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: fonts + "/" + f) as CFURL, .process, nil)
    }
    let m = demoModel()
    render(DemoPanel(model: m, flyout: TodoFlyoutState(), height: 1240), width: 360, height: 1240, scale: 2, to: out + "/panel.png")
    // The banner's column is short, so it leaves out AGY to give the agenda room.
    let banner = demoModel()
    banner.cfg.antigravityEnabled = false
    render(Banner(model: banner, flyout: demoFlyout(banner)), width: 1280, height: 640, scale: 2, to: out + "/header.png")
    // `build/promo <fonts> <out> variants` also checks the column in the outline theme and with Spotify paused.
    if CommandLine.arguments.count > 3 && CommandLine.arguments[3] == "variants" {
        let outline = demoModel()
        outline.cfg.theme = "outline"
        render(DemoPanel(model: outline, flyout: TodoFlyoutState(), height: 1240), width: 360, height: 1240, scale: 2,
               to: out + "/panel-outline.png")
        let paused = demoModel()
        if let s = paused.spotify {
            paused.spotify = SpotifyTrack(state: .paused, title: s.title, artist: s.artist, album: s.album,
                                          length: s.length, position: s.position, readAt: s.readAt)
        }
        render(DemoPanel(model: paused, flyout: TodoFlyoutState(), height: 1240), width: 360, height: 1240, scale: 2,
               to: out + "/panel-paused.png")
        // The backlog with its top task beside it, in titan and in the outline theme.
        for (name, theme) in [("backlog", "titan"), ("backlog-outline", "outline")] {
            let b = demoModel()
            b.cfg.theme = theme
            // Twice: the first pass places the flyout from the TASKS rows; the second draws it already placed,
            // so nothing in it is left partway through an animation.
            let f = demoBacklogFlyout(b)
            for _ in 0..<2 {
                render(DemoPanel(model: b, flyout: f, height: 1240, showBacklog: true),
                       width: DemoPanel.backlogWidth, height: 1240, scale: 2, to: out + "/\(name).png", settle: 6)
            }
        }
    }
}
