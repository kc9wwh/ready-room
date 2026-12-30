import AppKit
import CoreText
import ImageIO
import SwiftUI

/// Offline renders of the COMMS row, flyout and side panel in each state, over a stand-in wallpaper, so the look
/// can be checked without the screen. Nothing listens, speaks, runs claude, or touches files outside the temp
/// folder: the services are stubs, tasks and the session go to scratch files, and `Model.start()` never runs.

@MainActor final class SilentSpeech: CommsSpeech {
    func transcribe(_ wav: Data) async throws -> String { "" }
    func speak(_ text: String, play: @escaping @MainActor (Data) throws -> Void) async throws {}
}

@MainActor final class SilentAgent: CommsAgent {
    func send(_ prompt: String, resume: String?, permissions: @escaping @MainActor (PermissionEvent) -> Void,
              progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn {
        throw ClaudeRunError.cancelled
    }
    func answer(_ request: PermissionRequest, allow: Bool) {}
    func prepare(resume: String?) {}
    func discardPrepared() {}
    func cancel() {}
}

/// Holds every run open, so staged missions stay running; questions and tool calls are played in by hand.
@MainActor final class StagedMissionAgent: MissionAgent {
    private var emits: [String: @MainActor (PermissionEvent) -> Void] = [:]
    private var progresses: [String: @MainActor (TurnProgress) -> Void] = [:]
    func run(id: String, prompt: String, resume: String?, folder: String, briefFile: String, stardate: String, leader: String?,
             mode: MissionRunMode,
             permissions: @escaping @MainActor (PermissionEvent) -> Void,
             progress: @escaping @MainActor (TurnProgress) -> Void) async throws -> ClaudeTurn {
        emits[id] = permissions
        progresses[id] = progress
        while true { try await Task.sleep(nanoseconds: 3_600_000_000_000) }
    }
    func answer(id: String, _ request: PermissionRequest, allow: Bool) {}
    func cancel(id: String) {}
    func cancelAll() {}
    func ask(_ id: String, _ request: PermissionRequest) { emits[id]?(.asked(request)) }
    func doing(_ id: String, _ tool: String, _ input: JSONValue? = nil) { progresses[id]?(.tools([ToolCall(name: tool, input: input)])) }
    func stream(_ id: String, _ p: TurnProgress) { progresses[id]?(p) }
}

@MainActor final class SilentRecorder: CommsRecorder {
    var access: MicAccess { .granted }
    func requestAccess() async -> Bool { true }
    func start(level: @escaping (Float) -> Void, limit: @escaping () -> Void) throws {}
    func stop() -> Data? { nil }
    func cancel() {}
}

@MainActor final class SilentPlayer: CommsPlayer {
    func enqueue(_ wav: Data) throws {}
    func finish(_ done: @escaping () -> Void) { done() }
    func stop() {}
}

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("ready-room-comms-\(getpid())", isDirectory: true)

/// No cards: the scenes that aren't about away missions.
let quietMissions = MainActor.assumeIsolated { stagedMissions("quiet", []) }

/// A MissionControl over a scratch file holding `cards`. Any card that was live comes back INT, as after a restart.
@MainActor
func stagedMissions(_ name: String, _ cards: [AwayMission], agent: MissionAgent? = nil) -> MissionControl {
    let store = MissionStore(url: scratch.appendingPathComponent("missions-\(name).json"))
    try? store.save(MissionFile(nextNumber: cards.count + 1, missions: cards))
    return MissionControl(agent: agent ?? StagedMissionAgent(), store: store, root: scratch.appendingPathComponent("missions").path)
}

func card(_ id: String, _ title: String, _ description: String, _ status: AwayStatus, minutes: Double = 6, seen: Bool = false,
          result: MissionResult? = nil, error: String? = nil, leader: TeamLeader? = nil,
          checked: [Int] = [], debrief: [DebriefLine] = []) -> AwayMission {
    AwayMission(id: id, title: title, description: description, brief: description, folder: "/tmp/\(id)", sessionID: "s-\(id)",
                status: status, started: Date().addingTimeInterval(-minutes * 60), finished: status.isLive ? nil : Date(),
                result: result, error: error, seen: seen, reported: false, held: [],
                leader: leader, checked: checked, debrief: debrief)
}

func demoTasksFile() -> TodoFile {
    func task(_ n: Int, _ title: String, _ priority: String, _ due: String?) -> [String: Any] {
        ["id": String(format: "%08X-3B4D-4E5F-8A7B-1C2D3E4F5A6B", 0x7C1E0000 + n * 0x1111), "title": title, "notes": "",
         "priority": priority, "due": due ?? NSNull(), "pinned": true, "done": false,
         "created": "2026-12-01T15:00:00Z", "completed": NSNull()]
    }
    let tasks = [task(0, "Send Acme renewal proposal", "high", "2026-12-04"), task(1, "Finalize Q1 roadmap", "high", "2026-12-05"),
                 task(2, "Review platform RFC", "medium", "2026-12-08"), task(3, "Book flights for offsite", "low", nil)]
    let url = scratch.appendingPathComponent("tasks.json")
    try! JSONSerialization.data(withJSONObject: ["version": 1, "tasks": tasks]).write(to: url)
    return TodoFile(url: url)
}

func demoSpectrum() -> SpectrumFrame {
    let n = SpectrumAnalyzer.bandCount
    let levels: [Float] = (0..<n).map { i in
        let x = Float(i) / Float(n - 1)
        // A voice: little at the bottom, a body in the low mids, tailing off.
        let body = exp(-pow((x - 0.28) / 0.2, 2))
        return max(0.05, min(0.92, 0.12 + 0.72 * body + 0.08 * sin(Float(i) * 2.3)))
    }
    return SpectrumFrame(levels: levels, peaks: levels.map { min(1, $0 + 0.1) })
}

@MainActor
func demoModel() -> Model {
    let m = Model(todoFile: demoTasksFile())
    var cfg = AppConfig()
    cfg.registry = "NX-76884"
    cfg.claudeEnabled = true
    cfg.antigravityEnabled = false
    cfg.spotifyEnabled = false
    cfg.tasksEnabled = true
    cfg.atmosEnabled = true
    cfg.dax.enabled = true
    m.cfg = cfg
    let cal = Calendar.current
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 14, minute: 22))!
    m.now = now
    m.calendarStatus = .fullAccess
    func at(_ h: Int, _ min: Int) -> Date { cal.date(bySettingHour: h, minute: min, second: 0, of: now)! }
    m.events = [
        AgendaEvent(id: "1", title: "Launch readiness review", start: at(16, 0), end: at(16, 45), allDay: false,
                    calendarTitle: "Demo", rsvp: .accepted, link: nil),
        AgendaEvent(id: "2", title: "Family dinner", start: at(18, 0), end: at(19, 30), allDay: false,
                    calendarTitle: "Demo", rsvp: .accepted, link: nil),
    ]
    m.usage = ClaudeUsage(session: UsageWindow(utilization: 43, resetsAt: now.addingTimeInterval(2 * 3600)),
                          weekly: UsageWindow(utilization: 57, resetsAt: now.addingTimeInterval(4 * 86400)), fetchedAt: now)
    m.slack.enabled = true
    m.slack.unread = 13
    m.slack.mentions = 2
    m.slack.activity = 4
    m.slack.todos = 13
    m.slack.topChannel = "#help-customers"
    m.slack.topChannelCount = 3
    m.slack.loaded = true
    return m
}

@MainActor
func demoComms() -> CommsModel {
    var cfg = DaxConfig()
    cfg.enabled = true
    cfg.workdir = NSHomeDirectory() + "/repos/dax"
    let c = CommsModel(config: cfg, speech: SilentSpeech(), agent: SilentAgent(), recorder: SilentRecorder(), player: SilentPlayer(),
                       sessions: DaxSessionStore(url: scratch.appendingPathComponent("dax-session.json")))
    c.hotkeyHint = "⌃⌥D"
    return c
}

let earlier = [
    CommsExchange(id: 0, you: "What's next on my calendar?",
                  dax: "Launch readiness review at four, then family dinner at six. You've a clear hour and a half before the first."),
]
let pending = earlier + [CommsExchange(id: 1, you: "Draft a reply to Sam saying I'll have the RFC notes by Monday.", dax: nil)]
/// Mid-turn in phase 2: she said what she's about to do, and the tool is running.
let preamble = earlier + [CommsExchange(id: 1, you: "Anything from Sam in Slack today?", dax: "Let me check Slack.")]
let answered = earlier + [CommsExchange(id: 1, you: "Draft a reply to Sam saying I'll have the RFC notes by Monday.",
                                        dax: "Drafted. It says you'll send the RFC notes **Monday morning** and thanks Sam: [Open draft](https://mail.google.com/mail/u/0/#drafts?compose=abc%20123). The thread is https://fleetdm.slack.com/archives/C01/p17. Want me to send it?")]

/// The panel's top half with the COMMS row drawn over its slot, and the flyout out to the right when open.
struct CommsScene: View {
    let model: Model
    let comms: CommsModel
    let flyout: CommsFlyoutState
    let spectrum: SpectrumMonitor
    var missions: MissionControl = quietMissions
    var light = false
    /// The flyout's strip meters, and its DOCK ▸ cap when set (the app always shows it).
    var meters: StripMeters = .bars
    var dock: (() -> Void)? = nil

    static let panelWidth: CGFloat = 360
    static let height: CGFloat = 900
    static var width: CGFloat { panelWidth + FlyoutWindow.connector + CommsMetrics.panelSize.width + 24 }

    var body: some View {
        RootView(model: model)
            .frame(width: Self.panelWidth, height: Self.height, alignment: .top)
            .overlayPreferenceValue(TodoSlotFrame.self, alignment: .topLeading) { slot in
                ZStack(alignment: .topLeading) {
                    Color.clear
                    if let slot {
                        TodoRows(model: model, store: model.todos, flyout: TodoFlyoutState())
                            .frame(width: slot.width, height: slot.height)
                            .offset(x: slot.minX, y: slot.minY)
                    }
                }
            }
            .overlayPreferenceValue(CommsSlotFrame.self, alignment: .topLeading) { slot in
                ZStack(alignment: .topLeading) {
                    Color.clear
                    if let slot {
                        CommsRow(model: model, comms: comms, flyout: flyout, missions: missions)
                            .frame(width: slot.width, height: slot.height)
                            .offset(x: slot.minX, y: slot.minY)
                        if comms.isOpen { panel(slot) }
                    }
                }
            }
            .frame(width: Self.width, height: Self.height, alignment: .topLeading)
            .background(wallpaper)
    }

    /// Where CommsFlyoutWindow puts it: centered on the row, kept on screen, joined by the connector.
    private func panel(_ slot: CGRect) -> some View {
        let size = CommsMetrics.panelSize
        let r = TodoGeometry.detailRect(anchorY: slot.midY, x: slot.maxX + FlyoutWindow.connector, size: size,
                                        bounds: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        return CommsPanel(model: model, comms: comms, spectrum: spectrum,
                          arm: TodoArm(y: slot.midY - r.minY, length: r.minX - slot.maxX), meters: meters, dock: dock)
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .environment(\.colorScheme, .dark)
    }

    /// A stand-in desktop: dusk blues, or a pale one to check the text halo.
    private var wallpaper: some View {
        LinearGradient(colors: light ? [Color(hex: "#C9D6E3"), Color(hex: "#E8E1D3")] : [Color(hex: "#101828"), Color(hex: "#1E3A4C")],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

@MainActor
/// `crop` keeps only the top of the view, where COMMS and its flyout are.
func renderRep(_ view: some View, width: CGFloat, height: CGFloat, crop: CGFloat, scale: CGFloat) -> NSBitmapImageRep {
    let size = CGSize(width: width, height: height)
    let host = NSHostingView(rootView: view.frame(width: width, height: height))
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
    let shown = CGRect(x: 0, y: host.isFlipped ? 0 : height - crop, width: width, height: crop)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(crop * scale),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        print("render failed"); exit(1)
    }
    rep.size = shown.size
    host.cacheDisplay(in: shown, to: rep)
    return rep
}

@MainActor
func write(_ rep: NSBitmapImageRep, to path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
}

@MainActor
func render(_ view: some View, width: CGFloat, height: CGFloat, crop: CGFloat, scale: CGFloat, to path: String) {
    write(renderRep(view, width: width, height: height, crop: crop, scale: scale), to: path)
}

/// Draws `top` over `base`, like the flyout's content window over its glass underlay.
@MainActor
func renderComposite(base: some View, top: some View, width: CGFloat, height: CGFloat, crop: CGFloat,
                     scale: CGFloat, to path: String) {
    let baseRep = renderRep(base, width: width, height: height, crop: crop, scale: scale)
    let topRep = renderRep(top, width: width, height: height, crop: crop, scale: scale)
    guard let baseImage = baseRep.cgImage, let topImage = topRep.cgImage else {
        print("render failed: \(path)"); exit(1)
    }
    let w = baseImage.width, h = baseImage.height
    guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        print("render failed: \(path)"); exit(1)
    }
    let rect = CGRect(x: 0, y: 0, width: w, height: h)
    context.draw(baseImage, in: rect)
    context.draw(topImage, in: rect)
    guard let image = context.makeImage(),
          let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else {
        print("render failed: \(path)"); exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    print("wrote \(path) \(w)x\(h)")
}

/// The visualizer sheet: the ring at 260 pt and 58 pt in each mode, over the stand-in wallpaper.
struct VizSheet: View {
    let kind: DaxVisualizerKind
    let frames: [VizFrame]
    let theme: Theme
    /// Wide visualizers need a wider cell than the 290 pt the ring fits in.
    static func cell(_ kind: DaxVisualizerKind) -> CGFloat { max(290, VizSignal.size(of: kind, height: VizSignal.panelHeight(kind)).width + 14) }
    static func width(_ kind: DaxVisualizerKind) -> CGFloat { cell(kind) * 6 }
    static let height: CGFloat = 260 + 58 + 70

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 0) {
                ForEach(0..<frames.count, id: \.self) { i in
                    DaxVisualizer(kind: kind, frame: frames[i], theme: theme, height: VizSignal.panelHeight(kind)).frame(width: Self.cell(kind))
                }
            }
            HStack(spacing: 0) {
                ForEach(0..<frames.count, id: \.self) { i in
                    DaxVisualizer(kind: kind, frame: frames[i], theme: theme, height: VizSignal.miniHeight).frame(width: Self.cell(kind))
                }
            }
        }
        .padding(.top, 25)
        .frame(width: Self.width(kind), height: Self.height, alignment: .top)
        .background(LinearGradient(colors: [Color(hex: "#101828"), Color(hex: "#1E3A4C")], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// A frame stepped through the engine `n` times the way the driver would (no timer).
func steppedFrame(_ mode: VizMode, _ n: Int, bands: [Float] = [], level: Float = 0) -> VizFrame {
    let engine = VizEngine()
    var f = VizFrame.still(mode)
    for _ in 0..<n { f = engine.step(VizInput(mode: mode, bands: bands, level: level)) }
    return f
}

/// Frames for each mode.
func vizFrames() -> [VizFrame] {
    [steppedFrame(.speaking, 20, bands: demoSpectrum().levels), steppedFrame(.listening, 20, level: 0.7), steppedFrame(.working, 30),
     .still(.standby), .still(.approval), .still(.error)]
}

/// The frame the side panel's visualizer shows in a mode: moving ones stepped, the rest still.
func panelFrame(_ mode: VizMode) -> VizFrame {
    switch mode {
    case .speaking: return steppedFrame(.speaking, 20, bands: demoSpectrum().levels)
    case .listening: return steppedFrame(.listening, 20, level: 0.62)
    case .working: return steppedFrame(.working, 30)
    case .standby, .approval, .error: return .still(mode)
    }
}

/// A staged Mini-Elbow hover card for the offline ops renders.
struct OpsHoverRender {
    let item: DaxHoverItem
}

/// The side panel where CommsSidePanelWindow puts it on a 1728 × 1117 pt screen whose 37 pt menu bar is left
/// out of the visible frame, over the stand-in wallpaper.
struct SidePanelScene: View {
    let model: Model
    let comms: CommsModel
    let state: CommsSidePanelState
    let viz: VizDriver
    var missions: MissionControl = quietMissions
    var debrief: DebriefModel? = nil
    var debriefViz: VizDriver? = nil
    /// The Dax ops sub-panel, drawn to the side panel's left when it's open.
    var daxPanel: DaxPanelModel? = nil
    var hover: OpsHoverRender? = nil

    static let width: CGFloat = 1728, height: CGFloat = 1117, menuBar: CGFloat = 37
    @MainActor static let demoSpecs = SystemSpecsModel(preview: .demo)

    var body: some View {
        let visible = CGRect(x: 0, y: 0, width: Self.width, height: Self.height - Self.menuBar)
        let screen = CGRect(x: 0, y: 0, width: Self.width, height: Self.height)
        let f = CommsSidePanelMetrics.frame(screen: screen, visible: visible, width: CGFloat(model.cfg.width),
                                            margin: CGFloat(model.cfg.left), top: CGFloat(model.cfg.top),
                                            bottom: CGFloat(model.cfg.bottom), scale: 1)
        let df = DebriefMetrics.frame(panel: f, visible: visible, scale: 1)
        let titles = Dictionary(missions.missions.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let opsPanelWidth = DaxPanelSizing.panelWidth(payload: daxPanel?.payload, missionTitles: titles,
                                                      railWidth: CGFloat(model.cfg.railWidth),
                                                      backdropInset: PanelBackdrop.inset(model.cfg),
                                                      measure: DaxPanelTextMeasure.measure)
        let of = DaxPanelMetrics.frame(panel: f, visible: visible, scale: 1, panelWidth: opsPanelWidth)
        let activeDebrief = debrief ?? DebriefModel(missions: missions, speech: SilentSpeech(), voiceFor: { _ in SilentSpeech() }, recorder: SilentRecorder(), player: SilentPlayer(), otherVoiceBusy: { false })
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: "#101828"), Color(hex: "#1E3A4C")], startPoint: .topLeading, endPoint: .bottomTrailing)
            // AppKit's frame runs bottom-up; the scene runs top-down.
            CommsSidePanelRoot(model: model, comms: comms, state: state, viz: viz,
                               missions: missions, debrief: activeDebrief, specs: Self.demoSpecs, daxPanel: daxPanel)
                .frame(width: f.width, height: f.height)
                .offset(x: f.minX, y: Self.height - f.maxY)
            if let daxPanel, daxPanel.isOpen {
                DaxPanelRoot(model: model, daxPanel: daxPanel, missions: missions, state: state, sidePanelState: state)
                    .frame(width: of.width, height: of.height)
                    .offset(x: of.minX, y: Self.height - of.maxY)
            }
            if activeDebrief.openID != nil {
                DebriefDisplayRoot(model: model, comms: comms, debrief: activeDebrief, state: state,
                                   sidePanelState: state, missions: missions, viz: debriefViz ?? viz)
                    .frame(width: df.width, height: df.height)
                    .offset(x: df.minX, y: Self.height - df.maxY)
            }
        }
        .overlayPreferenceValue(DaxHoverRowFrames.self) { frames in
            if let daxPanel, daxPanel.isOpen, let hover, let rowInPanel = frames[hover.item.id] {
                let panelContent = DaxHoverCardGeometry.panelContentColumn(
                    windowFrame: of, railWidth: CGFloat(model.cfg.railWidth),
                    backdropInset: PanelBackdrop.inset(model.cfg), scale: 1)
                let maxCardW = min(DaxHoverCardMetrics.maxWidth,
                                   max(DaxHoverCardMetrics.minWidth, panelContent.width))
                let layout = DaxPanelTextMeasure.hoverLayout(for: hover.item, maxWidth: maxCardW)
                let sceneTop = Self.height - of.maxY
                let anchorTopDown = CGRect(x: of.minX + rowInPanel.minX,
                                           y: sceneTop + rowInPanel.minY,
                                           width: rowInPanel.width, height: rowInPanel.height)
                let anchorAppKit = CGRect(x: anchorTopDown.minX, y: Self.height - anchorTopDown.maxY,
                                          width: anchorTopDown.width, height: anchorTopDown.height)
                let cardRect = DaxHoverCardGeometry.frame(anchorRow: anchorAppKit, panelContent: panelContent,
                                                          cardSize: layout.size, visible: visible, scale: 1)
                ZStack(alignment: .topLeading) {
                    Color.clear
                    DaxPanelHoverCardView(theme: model.theme, item: hover.item, maxWidth: maxCardW)
                        .offset(x: cardRect.minX, y: Self.height - cardRect.maxY)
                }
                .frame(width: Self.width, height: Self.height, alignment: .topLeading)
            }
        }
        .frame(width: Self.width, height: Self.height)
    }
}

/// One side panel render: the COMMS state, its missions and what else the panel reads.
struct PanelScene {
    let name: String
    let state: CommsState
    let exchanges: [CommsExchange]
    var level: Float = 0
    var waiting = 0
    var count: Int? = nil
    var standbyNote: String? = nil
    var muted = false
    var kind = DaxVisualizerKind.ring
    var activity: String? = nil
    var quickApps: [QuickAppConfig] = []
    var quickAppRunning: [String: Bool] = [:]
    var panelWidth: Double? = nil
    var theme = "titan"
    var quickSlackUnread = false
    var quickTxtUnread = false
}

let calendarDone = CommsExchange(id: 0, you: "What's next on my calendar?",
                                 dax: "Launch readiness review at four, then family dinner at six.", status: .done)
let ciDone = CommsExchange(id: 1, you: "Did CI pass on the open pull request?", dax: "All green. Want me to ask for a review?", status: .done)
let summaryAsk = "Summarize #help-customers since Friday."
let summaryReply = "Forty-one threads since Friday. Most are about **single sign-on setup**, and three need an engineer: [Open the list](https://fleetdm.slack.com/archives/C01?q=sso%20setup), or https://fleetdm.slack.com/archives/C01/p1764. Want me to tag them?"
let historyRows: [(String, String?, MissionStatus)] = [
    ("What's next on my calendar?", "Launch readiness review at four.", .done),
    ("Did CI pass on the open pull request?", "All green. Want me to ask for a review?", .done),
    (summaryAsk, summaryReply, .done),
    ("Post that summary in #team-updates.", "I couldn't post it: sending Slack messages needs your approval.", .denied),
    ("How long until my next meeting?", "An hour and thirty-eight minutes.", .done),
    ("Draft a reply to Sam saying I'll have the RFC notes by Monday.", "Drafted. Want me to send it?", .done),
    ("Read me tomorrow's weather.", nil, .fault),
    ("Check CI again.", nil, .ended),
    ("Check CI again, please.", "Still green.", .done),
    ("Book a room for the launch review.", "Booking rooms needs your approval, so I left it.", .denied),
    ("What's left on my plate this afternoon?", "The launch review and two short replies.", .done),
    ("Thanks, that's all for now.", "Standing by.", .done),
]
let longHistory = historyRows.enumerated().map { CommsExchange(id: $0.offset, you: $0.element.0, dax: $0.element.1, status: $0.element.2) }

MainActor.assumeIsolated {
    let fonts = CommandLine.arguments[1]
    let out = CommandLine.arguments[2]
    for f in try! FileManager.default.contentsOfDirectory(atPath: fonts) where f.hasSuffix(".ttf") {
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: fonts + "/" + f) as CFURL, .process, nil)
    }
    try! FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let model = demoModel()
    let spectrum = SpectrumMonitor()
    spectrum.showStill(demoSpectrum())
    let denials = [
        PermissionDenial(toolName: "mcp__5fcb4fbd-7fec-4c08-a148-ee709caf9134__slack_send_message", toolUseID: "t1", detail: nil),
        PermissionDenial(toolName: "Write", toolUseID: "t2", detail: "/tmp/rfc-notes.md"),
    ]
    let write = PermissionRequest(requestID: "r1", toolName: "Write", toolUseID: "t3", detail: "/tmp/rfc-notes.md",
                                  input: .object(["file_path": .string("/tmp/rfc-notes.md"), "content": .string("Notes")]))
    let bash = PermissionRequest(requestID: "r2", toolName: "Bash", toolUseID: "t4", detail: "gh pr list --state open --json number,title",
                                 input: .object(["command": .string("gh pr list --state open --json number,title")]))
    // Name, state, exchanges, mic level, notice, panel out, pale wallpaper, questions waiting.
    let scenes: [(String, CommsState, [CommsExchange], Float, String?, Bool, Bool, Int)] = [
        ("standby", .standby, [], 0, nil, false, false, 0),
        ("mic-prompt", .standby, [], 0, "ALLOW THE MICROPHONE WHEN MACOS ASKS", true, false, 0),
        ("listening", .listening, earlier, 0.62, nil, true, false, 0),
        ("transcribing", .transcribing, earlier, 0, nil, true, false, 0),
        ("working", .working, pending, 0, nil, true, false, 0),
        ("speaking", .speaking, answered, 0, nil, true, false, 0),
        ("speaking-light", .speaking, answered, 0, nil, true, true, 0),
        ("awaiting-approval", .awaitingApproval(write), pending, 0, nil, true, false, 1),
        ("awaiting-approval-queue", .awaitingApproval(bash), pending, 0, nil, true, false, 3),
        ("needs-approval", .needsApproval(denials), answered, 0, nil, true, false, 0),
        ("error", .error(CommsProblem(title: "MLX-AUDIO OFFLINE", fix: "Start it with: voicemode service start mlx-audio")),
         earlier, 0, nil, true, false, 0),
        ("history", .standby, Array(repeating: answered, count: 3).enumerated().flatMap { n, list in
            list.map { CommsExchange(id: n * 2 + $0.id, you: $0.you, dax: $0.dax) } }, 0, nil, true, false, 0),
    ]
    for (name, state, exchanges, level, notice, open, light, waiting) in scenes {
        let comms = demoComms()
        comms.stage(state, exchanges: exchanges, level: level, workingSince: Date().addingTimeInterval(-12), notice: notice,
                    open: open, waiting: waiting)
        let flyout = CommsFlyoutState()
        flyout.phase = open ? .open : .closed
        render(CommsScene(model: model, comms: comms, flyout: flyout, spectrum: spectrum, light: light),
               width: CommsScene.width, height: CommsScene.height, crop: 400, scale: 2, to: "\(out)/comms-\(name).png")
    }
    // Working with a status line from her tool call, before and after she says what she's doing.
    for (name, exchanges) in [("working-tool", pending), ("working-preamble", preamble)] {
        let comms = demoComms()
        comms.stage(.working, exchanges: exchanges, workingSince: Date().addingTimeInterval(-12), activity: "SEARCHING SLACK…")
        let flyout = CommsFlyoutState()
        flyout.phase = .open
        render(CommsScene(model: model, comms: comms, flyout: flyout, spectrum: spectrum),
               width: CommsScene.width, height: CommsScene.height, crop: 400, scale: 2, to: "\(out)/comms-\(name).png")
    }
    // The flyout as the app draws it: DOCK ▸ before PIN, and the chosen visualizer at 58 pt while she speaks.
    let docked = demoComms(), ringing = demoComms()
    docked.stage(.standby, exchanges: earlier)
    ringing.stage(.speaking, exchanges: answered)
    let stripViz = VizDriver(comms: ringing, spectrum: spectrum)
    // The driver posts its first still on the next turn of the run loop; let it land before replacing it.
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    stripViz.showStill(panelFrame(.speaking))
    for (name, comms, meters) in [("dock", docked, StripMeters.bars), ("mini-ring", ringing, .visualizer(.ring, stripViz))] {
        let flyout = CommsFlyoutState()
        flyout.phase = .open
        render(CommsScene(model: model, comms: comms, flyout: flyout, spectrum: spectrum, meters: meters, dock: {}),
               width: CommsScene.width, height: CommsScene.height, crop: 400, scale: 2, to: "\(out)/comms-flyout-\(name).png")
    }
    let vizStates = vizFrames()
    for (kind, name) in [(DaxVisualizerKind.ring, "ring"), (.bloom, "bloom"), (.mesh, "mesh"), (.scope, "scope")] {
        render(VizSheet(kind: kind, frames: vizStates, theme: model.theme), width: VizSheet.width(kind), height: VizSheet.height,
               crop: VizSheet.height, scale: 2, to: "\(out)/viz-\(name).png")
    }
    let speakingRows = [calendarDone, ciDone, CommsExchange(id: 2, you: summaryAsk, dax: summaryReply, status: .active)]
    let panelScenes = [
        PanelScene(name: "standby", state: .standby, exchanges: []),
        PanelScene(name: "listening", state: .listening, exchanges: [calendarDone, ciDone], level: 0.62),
        PanelScene(name: "working", state: .working, exchanges: [calendarDone, ciDone, CommsExchange(id: 2, you: summaryAsk, dax: nil)]),
        PanelScene(name: "working-tool", state: .working,
                   exchanges: [calendarDone, ciDone, CommsExchange(id: 2, you: summaryAsk, dax: "Let me pull the thread up.")],
                   activity: "READING SLACK…"),
        PanelScene(name: "speaking", state: .speaking, exchanges: speakingRows),
        PanelScene(name: "approval", state: .awaitingApproval(write),
                   exchanges: [calendarDone, ciDone, CommsExchange(id: 2, you: summaryAsk, dax: summaryReply, status: .done),
                               CommsExchange(id: 3, you: "Save that summary to my notes.", dax: nil, status: .waiting)], waiting: 1),
        PanelScene(name: "error", state: .error(CommsProblem(title: "MLX-AUDIO OFFLINE", fix: "Start it with: voicemode service start mlx-audio")),
                   exchanges: [calendarDone, ciDone, CommsExchange(id: 2, you: "Read me tomorrow's weather.", dax: nil, status: .fault)],
                   standbyNote: CommsModel.offlineNote),
        PanelScene(name: "history", state: .standby, exchanges: longHistory, count: 23, muted: true),
        PanelScene(name: "quick-apps", state: .standby, exchanges: [calendarDone, ciDone],
                   quickApps: [
                       QuickAppConfig(label: "NOTES", bundleID: "com.apple.Notes"),
                       QuickAppConfig(label: "XCODE", bundleID: "com.apple.dt.Xcode"),
                       QuickAppConfig(label: "MUSIC", bundleID: "com.apple.Music"),
                   ],
                   quickAppRunning: ["com.apple.Notes": true, "com.apple.Music": true],
                   panelWidth: 400),
        PanelScene(name: "quick-unread-titan", state: .standby, exchanges: [calendarDone, ciDone],
                   quickSlackUnread: true, quickTxtUnread: true),
        PanelScene(name: "quick-unread-outline", state: .standby, exchanges: [calendarDone, ciDone],
                   theme: "outline", quickSlackUnread: true, quickTxtUnread: true),
    ] + [DaxVisualizerKind.bloom, .mesh, .scope].map { kind in
        PanelScene(name: "speaking-\(kind.rawValue)", state: .speaking, exchanges: speakingRows, kind: kind)
    }
    let opened = Calendar.current.date(bySettingHour: 8, minute: 14, second: 0, of: model.now)!
    for scene in panelScenes {
        model.cfg.width = scene.panelWidth ?? Double(CommsSidePanelMetrics.width)
        model.cfg.quickApps = scene.quickApps
        model.cfg.theme = scene.theme
        let comms = demoComms()
        comms.config.visualizer = scene.kind
        comms.stage(scene.state, exchanges: scene.exchanges, level: scene.level, workingSince: Date().addingTimeInterval(-12),
                    waiting: scene.waiting, exchangeCount: scene.count, channelOpened: scene.exchanges.isEmpty ? nil : opened,
                    activity: scene.activity)
        comms.standbyNote = scene.standbyNote
        comms.muted = scene.muted
        let viz = VizDriver(comms: comms, spectrum: spectrum)
        // The driver posts its first still on the next turn of the run loop; let it land before replacing it.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        viz.showStill(panelFrame(VizMode(scene.state)))
        let state = CommsSidePanelState()
        state.revealed = true
        state.phase = .open
        state.onScreen = true
        state.quickAppRunning = scene.quickAppRunning
        state.quickSlack = .minimized
        state.quickTxt = .idle
        state.quickSlackUnread = scene.quickSlackUnread
        state.quickTxtUnread = scene.quickTxtUnread
        render(SidePanelScene(model: model, comms: comms, state: state, viz: viz), width: SidePanelScene.width,
               height: SidePanelScene.height, crop: SidePanelScene.height, scale: 2, to: "\(out)/comms-panel-\(scene.name).png")
    }
    model.cfg.quickApps = []
    model.cfg.width = Double(CommsSidePanelMetrics.width)
    model.cfg.theme = "titan"
    renderMissionScenes(model: model, spectrum: spectrum, opened: opened, out: out)
    renderMissionLogScenes(model: model, out: out)
    renderOpsScenes(model: model, spectrum: spectrum, opened: opened, out: out)
    // Offline terminal renders preview the glass flyout over the bright stand-in wallpaper.
    model.cfg.glass = GlassStyle(on: true, tint: GlassStyle.defaultTint)
    // Representative screen inside the right-rail frame with a connector.
    render(TerminalOfflineScene(model: model), width: TerminalMetrics.defaultSize.width + TerminalMetrics.connector,
           height: TerminalMetrics.defaultSize.height, crop: TerminalMetrics.defaultSize.height, scale: 2,
           to: "\(out)/comms-terminal.png")
    renderComposite(base: TerminalFlyoutOfflineScene(model: model, layer: .underlay),
                    top: TerminalFlyoutOfflineScene(model: model),
                    width: TerminalFlyoutOfflineScene.size.width,
                    height: TerminalFlyoutOfflineScene.size.height, crop: TerminalFlyoutOfflineScene.size.height, scale: 2,
                    to: "\(out)/comms-terminal-flyout.png")
    renderComposite(base: SlackDockOfflineScene(model: model, layer: .underlay),
                    top: SlackDockOfflineScene(model: model),
                    width: SlackDockOfflineScene.size.width,
                    height: SlackDockOfflineScene.size.height, crop: SlackDockOfflineScene.size.height, scale: 2,
                    to: "\(out)/comms-slack-dock.png")
    let txtModel = MessagesModel()
    txtModel.loaded = true
    renderComposite(base: MessagesDockOfflineScene(model: model, messages: txtModel, layer: .underlay),
                    top: MessagesDockOfflineScene(model: model, messages: txtModel),
                    width: MessagesDockOfflineScene.size.width,
                    height: MessagesDockOfflineScene.size.height, crop: MessagesDockOfflineScene.size.height, scale: 2,
                    to: "\(out)/comms-txt-dock.png")
    renderQuickStackScenes(model: model, spectrum: spectrum, opened: opened, out: out)
    try? FileManager.default.removeItem(at: scratch)
}

/// The MISSIONS cards: every state, five at once, and the debrief display; and the COMMS row's light.
@MainActor
func renderMissionScenes(model: Model, spectrum: SpectrumMonitor, opened: Date, out: String) {
    // Three links, as a feature request mission returns them; a longer label shows its first word.
    let fr = MissionResult(summary: "Drafted an FR for SCIM group sync from Tuesday's Acme call. The draft is saved and the issue link is ready.",
                           links: [MissionLink(label: "Draft", target: "/tmp/M1/fr.md"),
                                   MissionLink(label: "Issue", target: "https://github.com/fleetdm/fleet/issues/new?title=x"),
                                   MissionLink(label: "Gong call (12-01)", target: "https://app.gong.io/call?id=1")],
                           assumptions: ["No Gong snippet for that part of the call", "Labeled it customer-acme from Salesforce",
                                         "Treated SCIM groups as the ask, not SCIM users"])
    let cleanFR = MissionResult(summary: "Checked okta-scim docs and verified the SSO guide.",
                                links: [MissionLink(label: "Draft", target: "/tmp/M2/notes.md")],
                                assumptions: ["Used fleetdm/fleet HEAD docs"])
    let debriefLog = [
        DebriefLine(speaker: .josh, text: "Is the customer label right?"),
        DebriefLine(speaker: .leader, text: "Pylon lists Acme under customer-acme, and Salesforce matches that account."),
        DebriefLine(speaker: .josh, text: "Got it. Did the Gong link point to the timestamp?"),
    ]
    let finished = [
        card("M1", "Acme SSO feature request", "FR from Tuesday's Acme call: SCIM group sync", .done, minutes: 14, result: fr,
             leader: TeamLeader(name: "Priya Okafor", voice: nil), checked: [0], debrief: debriefLog),
        card("M2", "Okta SCIM doc check", "Verified SSO guide against current release", .done, minutes: 8, seen: true, result: cleanFR,
             leader: TeamLeader(name: "Claire Holloway", voice: nil), checked: [0]),
        card("M3", "Globex FileVault key rotation", "Bash script and a Fleet policy for Globex", .fault, minutes: 30,
             error: "Stopped after 30 min", leader: TeamLeader(name: "Marcus Reid", voice: nil)),
        card("M4", "Initech TODO: macOS 26 support", "Research from Monday's call", .running, minutes: 9,
             leader: TeamLeader(name: "Owen Hale", voice: nil)),
    ]
    let write = PermissionRequest(requestID: "w1", toolName: "Write", toolUseID: "t-w1", detail: "~/repos/fleet-gitops/teams/globex.yml",
                                  input: .object(["file_path": .string(NSHomeDirectory() + "/repos/fleet-gitops/teams/globex.yml")]))
    // Finished cards, one interrupted, and one running: five at once (DEBRIEF red on M1, normal on M2/M3/M4).
    let mixedAgent = StagedMissionAgent()
    let mixed = stagedMissions("mixed", finished, agent: mixedAgent)
    _ = mixed.start(title: "Hooli osquery table", description: "Extension for Hooli's EDR agent state", brief: "Build it")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    mixedAgent.doing("M5", "mcp__claude_ai_Gong__get_transcript")
    // Live ones: running, waiting, and a sixth queued behind five.
    let liveAgent = StagedMissionAgent()
    let liveControl = stagedMissions("live", [], agent: liveAgent)
    for (title, about) in [("Acme SSO feature request", "FR from Tuesday's Acme call: SCIM group sync"),
                           ("Globex FileVault key rotation", "Bash script and a Fleet policy for Globex"),
                           ("Initech TODO: macOS 26 support", "Research from Monday's call"),
                           ("Umbrella bug report", "Login loop after the 4.62 upgrade"),
                           ("Hooli osquery table", "Extension for Hooli's EDR agent state"),
                           ("Stark GitOps review", "Check the Stark repo before cutover")] {
        _ = liveControl.start(title: title, description: about, brief: about)
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    liveAgent.doing("M1", "mcp__claude_ai_Gong__get_transcript")
    liveAgent.ask("M2", write)
    liveAgent.doing("M3", "mcp__claude_ai_Slack__slack_search_public")
    liveAgent.doing("M4", "mcp__github__search_issues")

    // Change-in-progress scene: M1 is running a change requested via talk.
    let changingAgent = StagedMissionAgent()
    let changingControl = stagedMissions("changing", [
        card("M1", "Acme SSO feature request", "FR from Tuesday's Acme call: SCIM group sync", .done, minutes: 14, result: fr,
             leader: TeamLeader(name: "Priya Okafor", voice: nil), checked: [0], debrief: debriefLog),
        card("M2", "Globex FileVault key rotation", "Bash script and a Fleet policy for Globex", .fault, minutes: 30,
             error: "Stopped after 30 min", leader: TeamLeader(name: "Marcus Reid", voice: nil)),
    ], agent: changingAgent)
    _ = changingControl.talk(id: "M1", text: "Update the Gong link to 14:20.")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    changingAgent.stream("M1", .text("I'll update that link in the draft."))
    changingAgent.stream("M1", .tools([ToolCall(name: "Edit", input: .object(["file_path": .string("/tmp/M1/fr.md")]))]))

    let scenes: [(String, MissionControl, String?, DebriefState, String)] = [
        ("missions", mixed, nil, .standby, ""),
        ("missions-live", liveControl, nil, .standby, ""),
        ("debrief-standby", mixed, "M1", .standby, ""),
        ("debrief-speaking", mixed, "M1", .speaking, "The Gong snippet starts at fourteen twenty, right where they asked for SCIM group sync."),
        ("debrief-working", changingControl, "M1", .working, "I'll update that link in the draft."),
        ("debrief-fault", mixed, "M3", .standby, ""),
    ]
    for (name, missions, openID, dState, liveReply) in scenes {
        let comms = demoComms()
        comms.config.display = .panel
        comms.stage(.standby, exchanges: [calendarDone, ciDone], channelOpened: opened)
        let viz = VizDriver(comms: comms, spectrum: spectrum)
        let debrief = DebriefModel(missions: missions, speech: SilentSpeech(), voiceFor: { _ in SilentSpeech() },
                                   recorder: SilentRecorder(), player: SilentPlayer(), otherVoiceBusy: { false })
        debrief.stage(openID: openID, state: dState, liveReply: liveReply)
        let dViz = VizDriver(mode: debrief.$state.map(VizMode.init).eraseToAnyPublisher(),
                             initial: VizMode(dState), level: { 0 }, spectrum: spectrum)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        viz.showStill(panelFrame(.standby))
        dViz.showStill(panelFrame(VizMode(dState)))
        let state = CommsSidePanelState()
        state.revealed = true
        state.phase = .open
        state.onScreen = true
        render(SidePanelScene(model: model, comms: comms, state: state, viz: viz,
                              missions: missions, debrief: debrief, debriefViz: dViz),
               width: SidePanelScene.width, height: SidePanelScene.height, crop: SidePanelScene.height, scale: 2,
               to: "\(out)/comms-panel-\(name).png")
    }
    // The COMMS row in flyout mode with a card waiting: the blinking light after the status line.
    let comms = demoComms()
    comms.stage(.standby, exchanges: [], open: false)
    let flyout = CommsFlyoutState()
    render(CommsScene(model: model, comms: comms, flyout: flyout, spectrum: spectrum, missions: liveControl),
           width: CommsScene.width, height: CommsScene.height, crop: 400, scale: 2, to: "\(out)/comms-mission-light.png")
}

/// The MISSION LOGS pop-out: its list and one debrief open, as it opens left of COMMS.
struct MissionLogsScene: View {
    let model: Model
    @ObservedObject var state: MissionLogsFlyoutState

    static let width: CGFloat = 1200, height: CGFloat = 800

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: "#101828"), Color(hex: "#1E3A4C")], startPoint: .topLeading, endPoint: .bottomTrailing)
            MissionLogsFlyoutRoot(model: model, state: state)
                .frame(width: Self.width, height: Self.height)
        }
        .frame(width: Self.width, height: Self.height)
    }
}

@MainActor
func renderMissionLogScenes(model: Model, out: String) {
    let root = scratch.appendingPathComponent("missions").path
    let day = root + "/2026/12/07"
    try? FileManager.default.createDirectory(atPath: day, withIntermediateDirectories: true)
    let briefs: [(String, String)] = [
        ("80931.5-priya-okafor-acme-sso.md", """
        ---
        stardate: 80931.5
        mission_number: M14
        commander: Priya Okafor
        summary: Drafted the Acme SSO feature request from Tuesday's call.
        ---

        # Acme SSO feature request

        ## What I found

        - SCIM **group** sync is the ask, not SCIM users.
        - The Gong call has the exact quote at 14:20.
        - Salesforce lists the account as `customer-acme`.

        ## Draft

        The pre-filled issue is ready for review.
        """),
        ("80931.5-hannah-lindholm-globex-fv.md", """
        ---
        stardate: 80931.5
        mission_number: M12
        commander: Hannah Lindholm
        summary: Checked Globex's FileVault rotation script against the Fleet policy.
        ---

        # Globex FileVault rotation

        The script and policy agree on the escrow key path.
        """),
        ("80930.4-claire-morales-initech.md", """
        ---
        stardate: 80930.4
        mission_number: M11
        commander: Claire Morales
        summary: Research on macOS 26 support from Monday's call.
        ---

        # Initech TODO: macOS 26 support

        Two open issues, one fixed in 4.92.
        """),
    ]
    for (name, text) in briefs {
        try? text.write(toFile: day + "/" + name, atomically: true, encoding: .utf8)
    }
    // An older brief from before the day folders, left at the root.
    try? "# Legacy debrief\n\nWritten before day folders existed.\n"
        .write(toFile: root + "/80926.0-m3-legacy.md", atomically: true, encoding: .utf8)

    let state = MissionLogsFlyoutState(root: root)
    state.reload()
    state.drawn = true
    state.phase = .open
    state.scale = 1
    func placeLogsPanel() {
        let window = CGSize(width: MissionLogsScene.width, height: MissionLogsScene.height)
        let size = MissionLogsMetrics.panelSize(reading: state.selectedID != nil, scale: 1,
                                                window: window, connector: FlyoutWindow.connector)
        state.panelRect = CGRect(x: MissionLogsMetrics.panelX(rightEdge: window.width,
                                                              connector: FlyoutWindow.connector,
                                                              width: size.width, scale: 1),
                                 y: (window.height - size.height) / 2, width: size.width, height: size.height)
        state.anchorY = window.height / 2
    }
    placeLogsPanel()
    render(MissionLogsScene(model: model, state: state), width: MissionLogsScene.width, height: MissionLogsScene.height,
           crop: MissionLogsScene.height, scale: 2, to: "\(out)/comms-mission-logs.png")
    if let first = state.logs.first {
        state.select(first.id)
        placeLogsPanel()
        render(MissionLogsScene(model: model, state: state), width: MissionLogsScene.width, height: MissionLogsScene.height,
               crop: MissionLogsScene.height, scale: 2, to: "\(out)/comms-mission-logs-reader.png")
    }
}

/// The Dax ops sub-panel beside the side panel: a dispatch receipt, a queue of approvals, and a structured
/// status brief. Missions are staged through a real MissionControl; nothing runs claude.
@MainActor
func renderOpsScenes(model: Model, spectrum: SpectrumMonitor, opened: Date, out: String) {
    // M13 is resumed from a fault so it's live (its id and leader kept); the rest are finished prep missions.
    let agent = StagedMissionAgent()
    let missions = stagedMissions("ops", [
        card("M13", "Netflix renewal pack", "Verify the renewal before Thursday's call", .fault, minutes: 4,
             leader: TeamLeader(name: "Priya Okafor", voice: nil)),
        card("M5", "Shopify prep", "Account notes for the renewal call", .done, minutes: 18, seen: true,
             result: MissionResult(summary: "Prep notes ready", links: [MissionLink(label: "Draft", target: "/tmp/M5/notes.md")], assumptions: [])),
        card("M6", "RV Tech prep", "Usage numbers from the quarter", .done, minutes: 12, seen: true,
             result: MissionResult(summary: "Numbers pulled", links: [MissionLink(label: "Sheet", target: "https://docs.google.com/spreadsheets/d/x")], assumptions: [])),
        card("M7", "SpaceX prep", "Renewal terms check", .done, minutes: 9, seen: true,
             result: MissionResult(summary: "Terms match", links: [], assumptions: [])),
        card("M8", "Block prep", "Seat count from Salesforce", .done, minutes: 7, seen: true,
             result: MissionResult(summary: "Seats counted", links: [MissionLink(label: "Notes", target: "/tmp/M8/notes.md")], assumptions: [])),
    ], agent: agent)
    missions.resume(id: "M13")
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    agent.doing("M13", "mcp__claude_ai_Gong__get_transcript")

    let scope = [
        DaxPanelCheckItem(id: "s1", text: "Sources: the Gong call and the Netflix Slack thread", checked: true, detail: nil),
        DaxPanelCheckItem(id: "s2", text: "Seat count against Salesforce", checked: false, detail: nil),
        DaxPanelCheckItem(id: "s3", text: "Renewal date and terms", checked: false, detail: nil),
        DaxPanelCheckItem(id: "s4", text: "Draft the one-page prep brief", checked: false, detail: nil),
    ]
    let dispatch = DaxPanelModel()
    dispatch.stage(payload: DaxPanelPayload.sanitized(
        id: "dispatch-m13", kind: .dispatch, title: "Netflix · M13",
        subtitle: "Away team dispatched: verifying the renewal pack",
        missionIDs: ["M13", "M5"],
        fields: [DaxPanelField(label: "LEADER", value: "Priya", tone: .accent)],
        checklist: scope))
    renderOps("ops-dispatch", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .working, dax: dispatch, out: out)

    let longCommand = """
        gh pr list -R fleetdm/fleet --state open --json number,title,labels,assignees --limit 200 \\
          | jq '.[] | select(.labels | any(.name == "customer-netflix")) | .number' \\
          | while read n; do gh pr view "$n" --json title,files,reviewDecision; done
        """
    let daxAsk = PermissionRequest(requestID: "r1", toolName: "Bash", toolUseID: "t1",
                                   detail: "gh pr list -R fleetdm/fleet",
                                   input: .object(["command": .string(longCommand),
                                                   "description": .string("List the open Netflix pull requests and their review state")]))
    let missionAsk = PermissionRequest(requestID: "r2", toolName: "Write", toolUseID: "t2",
                                       detail: "~/repos/fleet-gitops/teams/netflix.yml",
                                       input: .object(["file_path": .string(NSHomeDirectory() + "/repos/fleet-gitops/teams/netflix.yml"),
                                                       "content": .string("---\nname: Netflix\n")]))
    let approval = DaxPanelModel()
    approval.stage(payload: nil, approvals: [
        PendingApprovalItem(source: .dax, request: daxAsk),
        PendingApprovalItem(source: .mission(id: "M13", leader: "Priya"), request: missionAsk),
    ])
    renderOps("ops-approval", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .awaitingApproval(daxAsk), dax: approval, out: out)

    let fields = [
        DaxPanelField(label: "HOSTS", value: "1,204", tone: .accent),
        DaxPanelField(label: "RENEWAL", value: "14 DAYS", tone: .info),
        DaxPanelField(label: "RISK", value: "HIGH", tone: .alert),
        DaxPanelField(label: "OWNER", value: "Priya Okafor", tone: .normal),
        DaxPanelField(label: "SEATS", value: "240", tone: .accent),
        DaxPanelField(label: "SSO", value: "Okta · SCIM", tone: .info),
        DaxPanelField(label: "VERSION", value: "4.92.0", tone: .normal),
        DaxPanelField(label: "HEALTH", value: "AMBER", tone: .warn),
    ]
    let briefChecks = [
        DaxPanelCheckItem(id: "b1", text: "Sources checked", checked: true, detail: "Gong, Slack, Salesforce"),
        DaxPanelCheckItem(id: "b2", text: "Numbers reconciled", checked: true, detail: "1,204 hosts"),
        DaxPanelCheckItem(id: "b3", text: "Confirm the renewal owner", checked: false, detail: nil),
    ]
    let briefItems = [
        DaxPanelListItem(id: "i1", tag: "BLOCKER", text: "Legal is still reviewing the amendment", tone: .alert),
        DaxPanelListItem(id: "i2", tag: "FYI", text: "Okta tenant matches the SSO guide", tone: .info),
        DaxPanelListItem(id: "i3", tag: "DONE", text: "Prep brief sent to the team", tone: .dim),
    ]
    let briefLinks = [
        DaxPanelLink(label: "Account", target: "https://fleetdm.lightning.force.com/lightning/r/Account/001/view"),
        DaxPanelLink(label: "Notes", target: "/tmp/M13/notes.md"),
        DaxPanelLink(label: "Debrief", target: "mission:M13"),
    ]
    let brief = DaxPanelModel()
    brief.stage(payload: DaxPanelPayload.sanitized(
        id: "brief-netflix", kind: .brief, title: "Netflix renewal · status",
        subtitle: "What the away team has so far", missionIDs: ["M13"],
        fields: fields, checklist: briefChecks, items: briefItems, links: briefLinks), pinned: true)
    renderOps("ops-brief", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .speaking, dax: brief, out: out)

    let draftText = """
        Hey @Rafael Bivar, happy Fast-track Wednesday! Quick check-in on the migration. As of this morning you're on Fleet 5 with 1,131 active hosts: 900 macOS, 171 iOS, 59 iPadOS, and 1 Linux.

        How's it going on your end? Anything stuck, acting weird, or sitting on your question list? Drop it here and Jake and I will work through it today.

        _*~Josh*_ :spock-hand::skin-tone-2:
        """
    let draft = DaxPanelModel()
    draft.stage(payload: DaxPanelPayload.sanitized(
        id: "draft-rafael", kind: .brief, title: "Draft: check-in to Rafael in #fleet-at-opendoor",
        subtitle: "\"Rat\" = Rafael Bivar (Opendoor). Not sent.",
        items: [
            DaxPanelListItem(id: "d1", tag: "CHECK", text: "Is the ABM pending count 1,556? It was unclear in your voice note.", tone: .warn),
            DaxPanelListItem(id: "d2", tag: "OPEN", text: "Dec 10: Rafael asked us to set up the Okta conditional access migration", tone: .warn),
        ],
        code: DaxPanelCodeBlock(label: "DRAFT", text: draftText)))
    renderOps("ops-draft", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .speaking, dax: draft, out: out)

    let wideItems = [
        DaxPanelListItem(id: "w1", tag: "CONFLICT",
                         text: "Intro and Fleet 5 demo: Mike Oeschger, Huy, Alex with Manny and James walking through Fleet 5 MDM and GitOps workflows",
                         tone: .alert),
        DaxPanelListItem(id: "w2", tag: "KEEP OUT",
                         text: "Why now: new CIO, Jamf cost increases, pressure to cut platform spend before renewal",
                         tone: .warn),
        DaxPanelListItem(id: "w3", tag: "FOLLOW-UP",
                         text: "Manny told Mike that Andreas would be the CSM for this. You’re introducing James today instead — align before 1pm.",
                         tone: .info),
    ]
    let wide = DaxPanelModel()
    wide.stage(payload: DaxPanelPayload.sanitized(
        id: "brief-wide", kind: .brief, title: "Netflix renewal · status",
        subtitle: "Long tagged rows widen the panel within 2×",
        missionIDs: ["M13"], fields: Array(fields.prefix(4)), checklist: Array(briefChecks.prefix(2)),
        items: wideItems, links: briefLinks), pinned: true)
    renderOps("ops-wide", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .speaking, dax: wide, out: out)

    let overflowText = "Intro and Fleet 5 demo: Mike Oeschger, Huy, Alex with Manny and James walking through Fleet 5 MDM and GitOps workflows, including the declarative device management migration plan, the Okta SCIM cutover, the Jamf retirement timeline, and what every team owner needs to confirm before Thursday’s call with procurement."
    let overflow = DaxPanelModel()
    overflow.stage(payload: DaxPanelPayload.sanitized(
        id: "brief-overflow", kind: .brief, title: "Netflix renewal · status",
        subtitle: "Hover readout on a row past the 2× cap",
        missionIDs: [], fields: Array(fields.prefix(2)),
        items: [DaxPanelListItem(id: "o1", tag: "CONFLICT", text: overflowText, tone: .alert)]), pinned: true)
    renderOps("ops-overflow", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .speaking, dax: overflow, out: out)

    let hoverItem = DaxHoverItem(id: "info-o1-text", readout: "INFO · 01 · FULL READOUT",
                                 elbowLabel: "CONFLICT", text: overflowText, tone: .alert)
    let hover = OpsHoverRender(item: hoverItem)
    renderOps("ops-overflow-hover", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .speaking, dax: overflow, hover: hover, theme: "titan", out: out)
    renderOps("ops-overflow-hover-outline", model: model, spectrum: spectrum, opened: opened, missions: missions,
              state: .speaking, dax: overflow, hover: hover, theme: "outline", out: out)
}

/// Full-desktop stacked (TUI + a dock pane + DAX side panel) and dock-only scenes for verifying the
/// curved stacked redline, continuous QUICK bridge over glass, and flush pane wrapping. With
/// `messagesState` the dock is the Messages (TXT) pane instead of the Slack one.
struct QuickStackScene: View {
    static let width: CGFloat = 1728, height: CGFloat = 1440, menuBar: CGFloat = 37

    let model: Model
    let comms: CommsModel
    let sideState: CommsSidePanelState
    let viz: VizDriver
    let winFrame: CGRect
    let panelFrame: CGRect
    let slackState: SlackDockState
    var messagesState: MessagesDockState? = nil
    var messagesModel: MessagesModel? = nil
    let termState: TerminalFlyoutState?
    let tabs: TerminalTabsModel
    var layer = GlassLayer.content

    var body: some View {
        let debrief = DebriefModel(missions: quietMissions, speech: SilentSpeech(),
                                   voiceFor: { _ in SilentSpeech() }, recorder: SilentRecorder(),
                                   player: SilentPlayer(), otherVoiceBusy: { false })
        ZStack(alignment: .topLeading) {
            if layer == .underlay {
                LinearGradient(colors: [Color(hex: "#101828"), Color(hex: "#1E3A4C")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                Color.clear
            }
            ZStack(alignment: .topLeading) {
                Color.clear
                if let messagesState, let messagesModel {
                    MessagesDockRoot(model: model, messages: messagesModel, state: messagesState, layer: layer,
                                     offlineContent: AnyView(MessagesOfflineMockView()))
                } else {
                    SlackDockRoot(model: model, slack: model.slack, state: slackState, layer: layer,
                                  offlineContent: AnyView(SlackOfflineMockView()))
                }
                if let termState {
                    TerminalFlyoutRoot(model: model, state: termState, tabs: tabs, layer: layer)
                }
            }
            .frame(width: winFrame.width, height: winFrame.height, alignment: .topLeading)
            .clipped()
            .offset(x: winFrame.minX, y: Self.height - winFrame.maxY)
            CommsSidePanelRoot(model: model, comms: comms, state: sideState, viz: viz,
                               missions: quietMissions, debrief: debrief,
                               specs: SidePanelScene.demoSpecs, layer: layer)
                .frame(width: panelFrame.width, height: panelFrame.height, alignment: .topLeading)
                .clipped()
                .offset(x: panelFrame.minX, y: Self.height - panelFrame.maxY)
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
    }
}

@MainActor
func renderQuickStackScenes(model: Model, spectrum: SpectrumMonitor, opened: Date, out: String) {
    let visible = CGRect(x: 0, y: 0, width: QuickStackScene.width,
                         height: QuickStackScene.height - QuickStackScene.menuBar)
    let panel = CommsSidePanelMetrics.frame(in: visible, scale: 1)
    let win = TerminalGeometry.coverLeftFrame(commsPanel: panel, visible: visible, bottom: panel.minY)
    let comms = demoComms()
    comms.config.display = .panel
    comms.stage(.standby, exchanges: [], channelOpened: opened)
    let viz = VizDriver(comms: comms, spectrum: spectrum)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    viz.showStill(panelFrame(.standby))

    let sideState = CommsSidePanelState()
    sideState.revealed = true
    sideState.phase = .open
    sideState.onScreen = true

    // Measure the real QUICK anchor from CommsSidePanelRoot before laying out the panes.
    let probeDebrief = DebriefModel(missions: quietMissions, speech: SilentSpeech(),
                                    voiceFor: { _ in SilentSpeech() }, recorder: SilentRecorder(),
                                    player: SilentPlayer(), otherVoiceBusy: { false })
    let probeView = CommsSidePanelRoot(model: model, comms: comms, state: sideState, viz: viz,
                                       missions: quietMissions, debrief: probeDebrief,
                                       specs: SidePanelScene.demoSpecs, layer: .content)
        .frame(width: panel.width, height: panel.height)
    let host = NSHostingView(rootView: probeView)
    host.frame = CGRect(origin: .zero, size: panel.size)
    let probeWin = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    probeWin.contentView = host
    for _ in 0..<3 {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    let anchorY = sideState.tuiAnchorY.map { panel.maxY - $0 } ?? panel.midY
    // Both dock panes sit in the same slot (the TXT pane narrower, 500 pt to Slack's 1214); the
    // TXT page stands in for the mock interior, as loaded, with the bottom bar reading READY.
    let dockFrameRect = SlackDockGeometry.dockFrame(panel: panel, visible: visible, scale: 1, columnMaxX: nil)
    let slackState = SlackDockState()
    slackState.phase = .open
    slackState.scale = 1
    slackState.anchorY = win.maxY - anchorY
    slackState.panelRect = CGRect(x: dockFrameRect.minX - win.minX, y: win.maxY - dockFrameRect.maxY,
                                  width: dockFrameRect.width, height: dockFrameRect.height)
    let txtFrameRect = SlackDockGeometry.dockFrame(panel: panel, visible: visible, scale: 1, columnMaxX: nil,
                                                   width: MessagesDockMetrics.desiredWidth)
    let txtModel = MessagesModel()
    txtModel.loaded = true
    let txtState = MessagesDockState()
    txtState.phase = .open
    txtState.scale = 1
    txtState.anchorY = win.maxY - anchorY
    txtState.panelRect = CGRect(x: txtFrameRect.minX - win.minX, y: win.maxY - txtFrameRect.maxY,
                                width: txtFrameRect.width, height: txtFrameRect.height)

    let tabs = TerminalOfflineSessions.tabs(1) { TerminalDemo.loadGitopsDryRun($0) }
    let bottomLimit = dockFrameRect.maxY + SlackDockMetrics.gap
    let termFrame = TerminalGeometry.terminalPanel(commsPanel: panel, visible: visible, scale: 1,
                                                   anchorY: anchorY, columnMaxX: nil, inset: 0,
                                                   bottomLimit: bottomLimit)
    let placement = TerminalGeometry.connectorPlacement(panelScreenRect: termFrame, windowFrame: win,
                                                        anchorY: anchorY, scale: 1, inset: 0)
    let termState = TerminalFlyoutState()
    termState.phase = .open
    termState.scale = 1
    termState.anchorY = placement.barY
    termState.targetY = placement.targetY
    termState.stackedWithDock = true
    termState.panelRect = placement.panel

    for (name, txt, showTerm, tuiStatus) in [
        ("comms-stacked-quick", false, true, QuickTerminalStatus.open),
        ("comms-slack-only-quick", false, false, QuickTerminalStatus.idle),
        ("comms-txt-stacked-quick", true, true, QuickTerminalStatus.open),
        ("comms-txt-only-quick", true, false, QuickTerminalStatus.idle),
    ] {
        sideState.quickSlack = txt ? .idle : .open
        sideState.quickTxt = txt ? .open : .idle
        sideState.quickTerminal = tuiStatus
        sideState.quickTerminalTabs = showTerm ? 1 : 0
        renderComposite(
            base: QuickStackScene(model: model, comms: comms, sideState: sideState, viz: viz,
                                  winFrame: win, panelFrame: panel, slackState: slackState,
                                  messagesState: txt ? txtState : nil, messagesModel: txt ? txtModel : nil,
                                  termState: showTerm ? termState : nil, tabs: tabs, layer: .underlay),
            top: QuickStackScene(model: model, comms: comms, sideState: sideState, viz: viz,
                                 winFrame: win, panelFrame: panel, slackState: slackState,
                                 messagesState: txt ? txtState : nil, messagesModel: txt ? txtModel : nil,
                                 termState: showTerm ? termState : nil, tabs: tabs, layer: .content),
            width: QuickStackScene.width, height: QuickStackScene.height,
            crop: QuickStackScene.height, scale: 2, to: "\(out)/\(name).png"
        )
    }
}

/// One ops render: side panel and ops sub-panel over the stand-in wallpaper.
@MainActor
func renderOps(_ name: String, model: Model, spectrum: SpectrumMonitor, opened: Date, missions: MissionControl,
               state commsState: CommsState, dax: DaxPanelModel, hover: OpsHoverRender? = nil,
               theme: String? = nil, out: String) {
    let previousTheme = model.cfg.theme
    if let theme { model.cfg.theme = theme }
    defer { if theme != nil { model.cfg.theme = previousTheme } }
    let comms = demoComms()
    comms.config.display = .panel
    comms.stage(commsState, exchanges: [calendarDone, ciDone], channelOpened: opened)
    let viz = VizDriver(comms: comms, spectrum: spectrum)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    viz.showStill(panelFrame(VizMode(commsState)))
    let state = CommsSidePanelState()
    state.revealed = true
    state.phase = .open
    state.onScreen = true
    render(SidePanelScene(model: model, comms: comms, state: state, viz: viz, missions: missions,
                          daxPanel: dax, hover: hover),
           width: SidePanelScene.width, height: SidePanelScene.height, crop: SidePanelScene.height, scale: 2,
           to: "\(out)/\(name).png")
}
