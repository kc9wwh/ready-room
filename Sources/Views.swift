import AppKit
import SwiftUI

// MARK: - Type and shared styling

func lfont(_ size: CGFloat, _ weight: Int = 400) -> Font {
    .custom(weight >= 700 ? "Antonio-Bold" : weight >= 600 ? "Antonio-SemiBold" : "Antonio-Regular", size: size)
}

/// Dark halo so text stays readable when the panel floats over a light wallpaper.
struct Halo: ViewModifier {
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(0.9), radius: 1, x: 0, y: 1)
            .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 0)
    }
}

/// A filled LCARS surface, or a stroked one in the outline theme.
struct Surface: ViewModifier {
    let theme: Theme
    let hex: String
    let shape: AnyShape
    var solid = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if theme.outline && !solid {
            content
                .foregroundColor(Color(hex: hex))
                .background(shape.stroke(Color(hex: hex), lineWidth: 2))
        } else {
            content
                .foregroundColor(theme.ink(onHex: hex))
                .background(shape.fill(Color(hex: hex)))
        }
    }
}

extension View {
    func surface<S: Shape>(_ theme: Theme, _ hex: String, _ shape: S, solid: Bool = false) -> some View {
        modifier(Surface(theme: theme, hex: hex, shape: AnyShape(shape), solid: solid))
    }

    func surface(_ theme: Theme, _ hex: String, solid: Bool = false) -> some View {
        modifier(Surface(theme: theme, hex: hex, shape: AnyShape(Rectangle()), solid: solid))
    }
}

/// Fades its content in and out; used for red alert and the JOIN pill.
/// Driven by a timeline rather than SwiftUI's State property wrapper, which on current SDKs is a macro that needs full Xcode to build.
struct Pulse: ViewModifier {
    let active: Bool
    var low: Double = 0.4
    var period: Double = 0.8

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate / (period * 2) * 2 * Double.pi
                content.opacity(low + (1 - low) * (0.5 + 0.5 * cos(phase)))
            }
        } else {
            content
        }
    }
}

// MARK: - Frame section: the R2 rail, bars and content

/// One block of the column: a rail panel on the left, its content on the right, and optionally the bar
/// that opens or closes the frame. The rail, its elbows and their arms are one LElbowShape in one color;
/// a bar's first segment starts where the arm ends and takes the same color.
struct LSection<Content: View>: View {
    let theme: Theme
    var railWidth: CGFloat = LCARSSpec.railColumn
    let railHex: String
    /// The small code at the top of the rail panel, and the label at its bottom.
    var code: String? = nil
    var label = ""
    /// A short block after the rail panel (AGENDA's 04), or before it on a bottom frame.
    var sub: String? = nil
    var subHex: String? = nil
    /// The bar above the body, if this section opens its frame.
    var topSegments: [LBarSegment] = []
    /// The bar below the body, if this section closes its frame.
    var bottomSegments: [LBarSegment] = []
    /// The frame's outer top end: an elbow when there is a top bar, otherwise a small corner.
    var outerTop = false
    /// The frame's outer bottom end: an elbow when there is a bottom bar, otherwise a small corner.
    var outerBottom = false
    /// Content meets the rail and bar flush (MEDIA's VIDEO view).
    var flush = false
    var pulse = false
    /// Tabs under the code on the rail (MEDIA's AUDIO / VIDEO).
    var tabs: [RailTab] = []
    @ViewBuilder let content: Content

    private var elbow: CGFloat { LCARSSpec.outerElbow(rail: railWidth) }
    private var minHeight: CGFloat {
        guard !tabs.isEmpty else { return 0 }
        let bars = (topSegments.isEmpty ? 0 : LCARSSpec.bar) + (bottomSegments.isEmpty ? 0 : LCARSSpec.bar)
        return MediaSection.railMinHeight(tabs: tabs.count, elbow: elbow, bars: bars)
    }

    var body: some View {
        HStack(spacing: 0) {
            rail.frame(width: railWidth)
            VStack(spacing: 0) {
                if !topSegments.isEmpty { bar(topSegments) }
                bodyContent
                if !bottomSegments.isEmpty { bar(bottomSegments) }
            }
        }
        .background(alignment: .topLeading) {
            LElbowView(theme: theme, hex: railHex, rail: railWidth, top: topEnd, bottom: bottomEnd)
                .frame(width: LCARSElbow.armEnd(rail: railWidth))
                .modifier(Pulse(active: pulse, low: 0.55))
        }
        .frame(minHeight: minHeight)
    }

    private var topEnd: LCARSElbow.End {
        !topSegments.isEmpty ? .elbow : outerTop ? .corner(LCARSElbow.panelCorner) : .square
    }

    private var bottomEnd: LCARSElbow.End {
        !bottomSegments.isEmpty ? .elbow : outerBottom ? .corner(LCARSElbow.panelCorner) : .square
    }

    /// The rail's code and label (or its tabs), inset from the bars. The elbow behind draws the fill.
    private var rail: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: LCARSSpec.panelGap) {
                if let sub, outerBottom { subBlock(sub) }
                railPanel
                if let sub, !outerBottom { subBlock(sub) }
            }
            .padding(.top, topSegments.isEmpty ? 0 : LCARSSpec.bar)
            .padding(.bottom, bottomSegments.isEmpty ? 0 : LCARSSpec.bar)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private var railPanel: some View {
        if tabs.isEmpty {
            LRailPanel(theme: theme, code: code, label: label, fillHex: railHex, filled: false)
                .modifier(Pulse(active: pulse, low: 0.55))
        } else {
            // The tabs are the rail panels; there is no separate section label above them.
            VStack(spacing: LCARSSpec.panelGap) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { i, tab in
                    LRailPanel(theme: theme, code: tab.code, label: tab.label,
                               role: tab.active ? tab.activeHex : "railAtmos",
                               minHeight: MediaSection.tabHeight, solid: tab.active,
                               shape: i == 0 && topEnd == .elbow ? AnyShape(outerTopShape) : AnyShape(Rectangle()))
                        .frame(height: MediaSection.tabHeight)
                }
            }
            // Measure the whole stack, not each tab: the click window must cover every tab.
            .background(GeometryReader { g in
                Color.clear.preference(key: RailTabsFrame.self, value: g.frame(in: .named(RootView.space)))
            })
            .modifier(Pulse(active: pulse, low: 0.55))
        }
    }

    private var outerTopShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: max(0, elbow - LCARSSpec.bar), bottomLeadingRadius: 0,
                               bottomTrailingRadius: 0, topTrailingRadius: 0)
    }

    private func subBlock(_ text: String) -> some View {
        Text(text)
            .font(lfont(12, 700))
            .padding(.horizontal, 8).padding(.bottom, 3)
            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22, alignment: .bottomTrailing)
            .lcarsFill(theme, subHex ?? theme.hexValue("cap"), lit: !theme.outline, Rectangle())
    }

    private var bodyContent: some View {
        content
            .padding(.top, flush ? 0 : (topSegments.isEmpty ? 6 : 10))
            .padding(.bottom, flush ? 0 : (bottomSegments.isEmpty ? 6 : 10))
            .padding(.leading, flush ? 0 : LCARSSpec.contentInset)
            .padding(.trailing, flush ? 0 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(Halo())
    }

    /// The bar starts flush at the elbow's arm end, its first segment in the elbow's color.
    private func bar(_ segments: [LBarSegment]) -> some View {
        LBarSegments(theme: theme,
                     segments: LCARSFrameBar.resolve(segments, elbowHex: railHex)
                        + [LBarSegment("", role: "cap", width: LCARSSpec.capMinWidth)],
                     leadingCap: false, trailingCap: true)
            .padding(.leading, LCARSFrameBar.leadingInset)
            .frame(height: LCARSSpec.bar)
            .modifier(Pulse(active: pulse, low: 0.55))
    }
}

// MARK: - Root

struct ScaledRoot: View {
    @ObservedObject var model: Model

    var body: some View {
        GeometryReader { geo in
            let s = CGFloat(model.cfg.scale)
            RootView(model: model)
                .frame(width: geo.size.width / s, height: geo.size.height / s)
                .scaleEffect(s, anchor: .topLeading)
        }
    }
}

struct RootView: View {
    @ObservedObject var model: Model
    /// Unscaled panel coordinates, top-left origin; used to place the clickable audio controls.
    static let space = "readyRoomRoot"

    var body: some View {
        let t = model.theme
        let cfg = model.cfg
        let rw = CGFloat(cfg.railWidth)
        let cond = model.condition
        let isRed: Bool = { if case .red = cond { return true }; return false }()
        let alertHex: String? = {
            switch cond {
            case .red: return t.hexValue("alert")
            case .amber: return t.hexValue("warn")
            case .nominal: return nil
            }
        }()
        let media = model.showMedia
        let tasks = model.showTasks
        let enabled: [Int] = [
            cfg.atmosEnabled ? 0 : nil,
            cfg.claudeEnabled ? 1 : nil,
            model.showAntigravity ? 2 : nil,
            model.showComms ? 3 : nil,
            4,
            tasks ? 5 : nil,
            media ? 6 : nil,
        ].compactMap { $0 }
        let firstMain = enabled.first ?? 4
        let lastMain = enabled.last ?? 4
        let bottomBar = ColumnChrome.bottomBar(stardate: stardate(model.now))
        let mainTopBar = ColumnChrome.mainTopBar()

        VStack(spacing: LCARSSpec.panelGap) {
            // 01: the chrono's top frame, its elbow curving down into the condition bar.
            LSection(theme: t, railWidth: rw, railHex: alertHex ?? t.hexValue("railTop"),
                     code: "01-0422", label: "01",
                     bottomSegments: ColumnChrome.conditionBar(
                        condition: isRed ? "RED ALERT" : alertHex != nil ? "CONDITION AMBER" : "OPERATIONS",
                        conditionRole: isRed ? "alert" : alertHex != nil ? "warn" : "railTop",
                        registry: cfg.registry),
                     outerTop: true, pulse: isRed) {
                ChronoPanel(model: model)
            }
            .fixedSize(horizontal: false, vertical: true)

            // The main frame: its top elbow takes ATMOS's rail color and its sections hang off it.
            VStack(spacing: LCARSSpec.panelGap) {
                if cfg.atmosEnabled {
                    LSection(theme: t, railWidth: rw,
                             railHex: isRed ? t.hexValue("alert") : (alertHex ?? t.hexValue("railAtmos")),
                             code: "02-0045", label: "ATMOS",
                             topSegments: firstMain == 0 ? mainTopBar : [],
                             bottomSegments: lastMain == 0 ? bottomBar : [],
                             outerTop: firstMain == 0, outerBottom: lastMain == 0, pulse: isRed) {
                        PopoutObserver(popouts: model.popouts) {
                            AtmosPanel(model: model,
                                       alertFlashing: model.popouts.isFlashing(.weather),
                                       alertConnector: model.popouts.connector(for: .weather))
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                if cfg.claudeEnabled {
                    LSection(theme: t, railWidth: rw, railHex: t.hexValue("railCore"),
                             code: "03-1701", label: "CLAUDE",
                             topSegments: firstMain == 1 ? mainTopBar : [],
                             bottomSegments: lastMain == 1 ? bottomBar : [],
                             outerTop: firstMain == 1, outerBottom: lastMain == 1) {
                        ClaudePanel(model: model)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                if model.showAntigravity {
                    LSection(theme: t, railWidth: rw, railHex: t.hexValue("cap"),
                             code: "04-2601", label: "AGY",
                             topSegments: firstMain == 2 ? mainTopBar : [],
                             bottomSegments: lastMain == 2 ? bottomBar : [],
                             outerTop: firstMain == 2, outerBottom: lastMain == 2) {
                        AntigravityPanel(model: model)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                if model.showComms {
                    // Below the AI agents, above the agenda. The TALK button and status are drawn by
                    // CommsSlotWindow over this section's slot.
                    LSection(theme: t, railWidth: rw, railHex: t.hexValue("accent"), label: "COMMS",
                             topSegments: firstMain == 3 ? mainTopBar : [],
                             bottomSegments: lastMain == 3 ? bottomBar : [],
                             outerTop: firstMain == 3, outerBottom: lastMain == 3) {
                        CommsSlot()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                LSection(theme: t, railWidth: rw, railHex: t.hexValue("railAgenda"),
                         code: "06-1206", label: "AGENDA", sub: "04", subHex: t.hexValue("subAgenda"),
                         topSegments: firstMain == 4 ? mainTopBar : [],
                         bottomSegments: lastMain == 4 ? bottomBar : [],
                         outerTop: firstMain == 4, outerBottom: lastMain == 4) {
                    AgendaPanel(model: model)
                }
                .frame(maxHeight: .infinity)

                if tasks {
                    // The rows are drawn by TodoRowsWindow over this section's slot.
                    LSection(theme: t, railWidth: rw, railHex: t.hexValue("railCore"),
                             code: "07-0007", label: "TASKS",
                             topSegments: firstMain == 5 ? mainTopBar : [],
                             bottomSegments: lastMain == 5 ? bottomBar : [],
                             outerTop: firstMain == 5, outerBottom: lastMain == 5) {
                        TodoSlot(model: model)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                if media {
                    // The AUDIO / VIDEO (and DECK in VIDEO mode) tabs are drawn here as rail panels;
                    // MediaTabsWindow puts real buttons over them.
                    PopoutObserver(popouts: model.popouts) {
                        let lit = MediaSection.activeTab(media: cfg.media, deckOpen: model.deckOpen)
                        let plexFlash = model.popouts.isFlashing(.plex)
                        let plexStub = model.popouts.connector(for: .plex) == .stubAndCap
                        let tabs = MediaSection.tabs(media: cfg.media).map { tab in
                            let deckFlash = tab == .deck && plexFlash
                            return RailTab(label: tab.label, active: tab == lit || deckFlash,
                                           activeHex: deckFlash ? "alert" : (tab == .deck ? "pillNext" : "accent"),
                                           code: MediaSection.code(tab))
                        }
                        LSection(theme: t, railWidth: rw, railHex: t.hexValue("railAtmos"),
                                 topSegments: firstMain == 6 ? mainTopBar : [],
                                 bottomSegments: lastMain == 6 ? bottomBar : [],
                                 outerTop: firstMain == 6, outerBottom: lastMain == 6,
                                 flush: true, tabs: tabs) {
                            MediaPanel(model: model, deckStub: plexStub)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, LCARSSpec.frameDivider - LCARSSpec.panelGap)
            .frame(maxHeight: .infinity)
        }
        .foregroundColor(t("text"))
        .padding(PanelBackdrop.inset(cfg))
        .background { PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40) }
        .coordinateSpace(name: RootView.space)
        .onPreferenceChange(AtmosAlertFrame.self) { model.atmosAlertFrame = $0 }
        .onPreferenceChange(AudioControlsFrame.self) { model.audioControlsFrame = $0 }
        .onPreferenceChange(TodoSlotFrame.self) { model.todoSlotFrame = $0 }
        .onPreferenceChange(CommsSlotFrame.self) { model.commsSlotFrame = $0 }
        .onPreferenceChange(RailTabsFrame.self) { model.mediaTabsFrame = $0 }
        .onPreferenceChange(VideoSlotFrame.self) { model.videoSlotFrame = $0 }
    }
}

struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - 01 Operations: time, date, next engagement

struct ChronoPanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let t = model.theme
        let now = model.now
        let c = parts(now)
        let date = "\(dow(now)) \(p2(c.day ?? 1)) \(MON[max(0, (c.month ?? 1) - 1)])"
        let week = ColumnChrome.weekNumber(now)

        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 14) {
                Text(clockText(now, model.cfg.hour24))
                    .font(lfont(65)).tracking(0.8).foregroundColor(t("numeral")).fixedSize()
                VStack(alignment: .leading, spacing: 1) {
                    Text(date).font(lfont(22)).tracking(0.9).foregroundColor(t("accent")).lineLimit(1)
                    Text("\(String(c.year ?? 0)) · WEEK \(week)")
                        .font(lfont(12)).tracking(1).foregroundColor(t("labelHi")).lineLimit(1)
                }
                // The clock's 65 pt face carries more leading above its digits; nudge the date to their top.
                .padding(.top, 12)
                Spacer(minLength: 0)
            }
            if let cur = model.currentEvent {
                Text("IN PROGRESS · \(duration(cur.end.timeIntervalSince(now))) LEFT")
                    .font(lfont(10, 700)).tracking(1).foregroundColor(t("labelHi")).lineLimit(1)
                Text(cur.title.uppercased()).font(lfont(15, 600)).foregroundColor(t("accent")).lineLimit(1)
            } else if let next = model.nextEvent {
                Text("NEXT · T-\(duration(next.start.timeIntervalSince(now)))")
                    .font(lfont(10, 700)).tracking(1).foregroundColor(t("labelHi")).lineLimit(1)
                Text(next.title.uppercased()).font(lfont(15, 600)).foregroundColor(t("info")).lineLimit(1)
            } else {
                Text("NO SCHEDULED ENGAGEMENTS").font(lfont(14)).foregroundColor(t("dim")).lineLimit(1)
            }
            LCascade(theme: t, rows: cascade(now: now, week: week), alignment: .trailing,
                     cellWidth: ColumnChrome.cascadeBlockWidth / CGFloat(ColumnChrome.cascadeWidth))
                .frame(width: ColumnChrome.cascadeBlockWidth)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 4)
        }
    }

    /// The chrono's data cascade: every token is live, from the stardate and clock to the rail codes
    /// and the meters' percentages. No filler.
    private func cascade(now: Date, week: Int) -> [String] {
        var tokens = [stardate(now).replacingOccurrences(of: ".", with: ""),
                      model.cfg.registry.filter(\.isNumber),
                      "0045", "1701", "2601", "1206", "0007", "0405",
                      ColumnChrome.clockDigits(now), "\(week)"]
        if let u = model.usage {
            if let s = u.session { tokens.append("\(Int(s.utilization.rounded()))") }
            if let w = u.weekly { tokens.append("\(Int(w.utilization.rounded()))") }
        }
        if let a = model.antigravity {
            for g in a.groups.prefix(2) {
                if let s = g.session { tokens.append("\(Int(s.used.rounded()))") }
                if let w = g.weekly { tokens.append("\(Int(w.used.rounded()))") }
            }
        }
        if let cur = model.currentEvent {
            tokens.append("\(max(0, Int(cur.end.timeIntervalSince(now) / 60)))")
        }
        return ColumnChrome.cascadeRows(tokens)
    }
}

// MARK: - ATMOS: compact weather strip

struct AtmosPanel: View {
    @ObservedObject var model: Model
    var alertFlashing = false
    var alertConnector: PopoutConnector? = nil

    var body: some View {
        let t = model.theme
        let cfg = model.cfg
        let s = model.station
        let f = model.forecast
        let now = model.now
        let temp = s?.temp ?? f?.temp

        if temp == nil && f == nil {
            Text(cfg.wxBase.isEmpty && cfg.lat == nil ? "SET wxBase OR lat/lon IN CONFIG.JSON" : "NO SENSOR LINK")
                .font(lfont(13)).tracking(0.8).foregroundColor(t("warn"))
        } else {
            let hi = s?.hi ?? f?.days.first?.hi
            let lo = s?.lo ?? f?.days.first?.lo
            let wind: String = {
                if let s {
                    if (s.wind ?? 0) == 0 { return "CALM" }
                    return "\(s.windText) \(s.windDir)".trimmingCharacters(in: .whitespaces)
                }
                guard let w = f?.wind else { return "–" }
                return w < 0.5 ? "CALM" : "\(Int(w.rounded())) \(compass(f?.windDir))"
            }()
            let gust = s?.gust ?? f?.gust.map { "\(Int($0.rounded()))" }
            let humidity = s?.humidity ?? f?.humidity.map { "\(Int($0.rounded()))" }
            let rain = s?.rain ?? f?.days.first.map { String(format: "%.2f", $0.rain) }
            let feels = s?.feels ?? f?.feels
            let contentWidth = max(120, CGFloat(cfg.width) - CGFloat(cfg.railWidth) - LCARSSpec.contentInset - 8)
            let reads = Weather.readout(humidity: "\(humidity ?? "–")%", wind: wind, gust: gust, rain: rain ?? "–",
                                        feels: feels.map { "\(Int($0.rounded()))°" }, width: contentWidth)
            let hours = Array((f?.hours ?? []).filter { $0.at > now }.prefix(cfg.atmosHours))

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 10) {
                    // One string, as the mock draws it: the degree sign in the numeral's own font and size.
                    Text(temp.map { "\(Int($0.rounded()))°" } ?? "–")
                        .font(lfont(54)).foregroundColor(t("numeral"))
                        .fixedSize()
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text((f?.code.flatMap { Weather.wmo[$0] } ?? "–").uppercased()).font(lfont(18))
                            if let hi, let lo, hi.isFinite, lo.isFinite {
                                Text("H \(Int(hi.rounded()))° L \(Int(lo.rounded()))°").font(lfont(13)).foregroundColor(t("text"))
                            }
                        }
                        .foregroundColor(t("info")).lineLimit(1)
                        readout(reads, t: t)
                        .font(lfont(11)).tracking(0.6).foregroundColor(t("dim")).lineLimit(1)
                    }
                }
                if !hours.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(hours, id: \.at) { h in
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 2).fill(t("lineDim")).frame(height: 4)
                                HStack(spacing: 3) {
                                    Text(p2(parts(h.at).hour ?? 0)).font(lfont(10)).foregroundColor(t("dim"))
                                    Text("\(Int(h.temp.rounded()))°").font(lfont(12))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                statusLine(t: t, s: s, now: now)
            }
        }
    }

    /// "HUM 86%  ·  WIND CALM G9  ·  …" with labels dimmed and values bright.
    private func readout(_ reads: [WxReadout], t: Theme) -> Text {
        var out = Text("")
        for (i, r) in reads.enumerated() {
            if i > 0 { out = out + Text("  ·  ") }
            out = out + Text(r.label + " ") + Text(r.value).foregroundColor(t("text"))
        }
        return out
    }

    @ViewBuilder
    private func statusLine(t: Theme, s: StationReading?, now: Date) -> some View {
        switch model.condition {
        case .red(let text):
            alertStatus(text, color: t("alert"), pulse: true)
        case .amber(let text):
            alertStatus(text, color: t("warn"), pulse: false)
        case .nominal:
            Group {
                if let s {
                    let stale = s.epoch.map { now.timeIntervalSince1970 - $0 > 900 } ?? false
                    Text("\(s.title.uppercased()) · DATA \(s.dataTime.isEmpty ? "–" : s.dataTime) · \(stale ? "STALE" : "NOMINAL")")
                        .font(lfont(10)).tracking(0.8).foregroundColor(stale ? t("warn") : t("dim")).lineLimit(1)
                } else {
                    Text("OPEN-METEO · NOMINAL").font(lfont(10)).tracking(0.8).foregroundColor(t("dim")).lineLimit(1)
                }
            }
            .preference(key: AtmosAlertFrame.self, value: nil)
        }
    }

    @ViewBuilder
    private func alertStatus(_ text: String, color: Color, pulse: Bool) -> some View {
        let fg = alertFlashing ? model.theme("alert") : color
        let label = Text("▲ " + text).font(lfont(10)).tracking(0.8).foregroundColor(fg).lineLimit(1)
            .modifier(Pulse(active: pulse && !alertFlashing, low: 0.35, period: 0.6))
            .padding(.horizontal, alertFlashing ? 4 : 0)
            .background {
                if alertFlashing {
                    RoundedRectangle(cornerRadius: 4).fill(model.theme("alert").opacity(0.28))
                }
            }
        let line = HStack(spacing: 4) {
            label
            Spacer(minLength: 4)
            if alertConnector == .stubAndCap {
                LSegmentShape(first: false, last: true, radius: FlyoutWindow.barHeight / 2)
                    .fill(color)
                    .frame(width: 14, height: FlyoutWindow.barHeight)
                    .padding(.trailing, -8)
            }
        }
        if model.alerts.isEmpty {
            line.preference(key: AtmosAlertFrame.self, value: nil)
        } else {
            line
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { g in
                    Color.clear.preference(key: AtmosAlertFrame.self, value: g.frame(in: .named(RootView.space)))
                })
        }
    }
}

// MARK: - CLAUDE: plan usage

struct ClaudePanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let t = model.theme
        if let u = model.usage {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 12) {
                    if let w = u.session {
                        UsageMeter(model: model, label: "SESSION", used: w.utilization, resetsAt: w.resetsAt, length: 5 * 3600, weekly: false)
                    }
                    if let w = u.weekly {
                        UsageMeter(model: model, label: "WEEKLY", used: w.utilization, resetsAt: w.resetsAt, length: 7 * 86_400, weekly: true)
                    }
                }
                if let credits = u.credits {
                    let color = t(usageRole(used: credits.percent, expected: nil, cfg: model.cfg))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("CREDITS").font(lfont(12)).tracking(0.9).foregroundColor(t("labelHi")).lineLimit(1).fixedSize()
                            Spacer(minLength: 2)
                            Text("\(dollars(credits.used)) / \(dollars(credits.limit))")
                                .font(lfont(10)).foregroundColor(color).lineLimit(1).fixedSize()
                        }
                        Meter(percent: credits.percent, color: color, off: t("dim").opacity(0.28), segments: 24)
                    }
                }
                // The last good reading stays up; say how old it is when a refresh is failing.
                if model.usageError != nil || model.now.timeIntervalSince(u.fetchedAt) > 1800 {
                    Text("CACHED \(duration(model.now.timeIntervalSince(u.fetchedAt))) AGO · \(shortStatus)")
                        .font(lfont(10)).tracking(0.8).foregroundColor(t("warn")).lineLimit(1)
                }
            }
        } else {
            Text(longStatus).font(lfont(12)).tracking(0.6).foregroundColor(t("warn")).lineLimit(2)
        }
    }

    private var retryAt: String { clockText(model.claudeNextAttempt, true) }

    private var shortStatus: String {
        switch model.usageError {
        case .rateLimited?: return "ENDPOINT BUSY · RETRY \(retryAt)"
        case .expired?: return "OPEN CLAUDE CODE TO RENEW"
        case .noToken?: return "NOT LOGGED IN"
        case .denied?: return "KEYCHAIN DECLINED"
        case .notSignedIn?: return "SIGN IN FROM MENU"
        case .unauthorized?: return "SESSION EXPIRED · SIGN IN"
        case .cloudflareBlocked?: return "CLOUDFLARE CHECK · REFRESH IN MENU"
        case .noOrganization?: return "NO CLAUDE ORG"
        case .http(let code)?: return "HTTP \(code)"
        case .offline?: return "OFFLINE"
        case nil: return "REFRESHING"
        }
    }

    private var longStatus: String {
        switch model.usageError {
        case .noToken?: return "LOG CLAUDE CODE INTO YOUR CLAUDE PLAN (/LOGIN)"
        case .denied?: return "KEYCHAIN ACCESS DECLINED · RELOAD FROM THE MENU TO RETRY"
        case .expired?: return "CLAUDE CODE TOKEN EXPIRED · OPEN CLAUDE CODE TO RENEW IT"
        case .notSignedIn?: return "SIGN IN TO CLAUDE.AI FROM THE MENU"
        case .unauthorized?: return "CLAUDE.AI SESSION EXPIRED · SIGN IN FROM THE MENU"
        case .cloudflareBlocked?: return "CLOUDFLARE CHECK · CHOOSE CLAUDE ▸ REFRESH SESSION"
        case .noOrganization?: return "NO CLAUDE.AI ORGANIZATION FOUND FOR THIS ACCOUNT"
        case .rateLimited?: return "USAGE ENDPOINT BUSY (429) · RETRY \(retryAt)"
        case .http(let code)?:
            return model.cfg.claudeSource == .oauth && (code == 401 || code == 403)
                ? "TOKEN REFUSED · RUN /LOGIN IN CLAUDE CODE"
                : "LINK FAULT · HTTP \(code)"
        case .offline?: return "LINK FAULT · OFFLINE"
        case nil: return "AWAITING TELEMETRY"
        }
    }
}

// MARK: - Usage meters with pace

/// How far through its window a quota is, as a percent: where usage would sit at an even burn rate.
func expectedPercent(resetsAt: Date?, length: TimeInterval?, now: Date) -> Double? {
    guard let r = resetsAt, let len = length, len > 0 else { return nil }
    let left = r.timeIntervalSince(now)
    guard left >= 0, left <= len * 1.05 else { return nil }
    return max(0, min(100, (len - left) / len * 100))
}

/// Theme role for a meter. With pace on: under pace is normal, near or a little past pace is yellow,
/// well past it (or out of quota) is red. Without a reset time it falls back to 70% / 90% thresholds.
func usageRole(used: Double, expected: Double?, cfg: AppConfig) -> String {
    if used >= 100 { return "alert" }
    if cfg.paceEnabled, let e = expected {
        let ahead = used - e
        if ahead > cfg.paceAlertOver { return "alert" }
        if ahead >= -cfg.paceWarnWithin && used >= 10 { return "warn" }
        return "meterOk"
    }
    return used >= 90 ? "alert" : used >= 70 ? "warn" : "meterOk"
}

struct UsageMeter: View {
    @ObservedObject var model: Model
    let label: String
    let used: Double
    let resetsAt: Date?
    let length: TimeInterval?
    let weekly: Bool

    var body: some View {
        let t = model.theme
        let now = model.now
        let expected = expectedPercent(resetsAt: resetsAt, length: length, now: now)
        let color = t(usageRole(used: used, expected: expected, cfg: model.cfg))
        let reset: String = {
            guard let r = resetsAt else { return "" }
            return weekly ? "\(dow(r)) \(clockText(r, true))" : duration(r.timeIntervalSince(now))
        }()

        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(label).font(lfont(12)).tracking(0.9).foregroundColor(t("labelHi")).lineLimit(1).fixedSize()
                if !reset.isEmpty {
                    Text("↻ " + reset).font(lfont(10)).foregroundColor(t("dim")).lineLimit(1)
                }
                Spacer(minLength: 2)
                Text("\(Int(used.rounded()))%").font(lfont(22)).foregroundColor(color).fixedSize()
            }
            Meter(percent: used, color: color, off: t("dim").opacity(0.28),
                  marker: model.cfg.paceEnabled ? expected : nil, markerColor: t("text"))
        }
        .frame(maxWidth: .infinity)
    }
}

/// "$26.55" for a dollar amount.
func dollars(_ amount: Double) -> String { String(format: "$%.2f", amount) }

struct Meter: View {
    let percent: Double
    let color: Color
    let off: Color
    var segments = 12
    var height: CGFloat = 9
    /// Pace marker: where usage would be at an even burn rate.
    var marker: Double? = nil
    var markerColor: Color = .white

    var body: some View {
        let on = Int((max(0, min(100, percent)) / 100 * Double(segments)).rounded())
        HStack(spacing: 3) {
            ForEach(0..<segments, id: \.self) { i in
                UnevenRoundedRectangle(topLeadingRadius: i == 0 ? 5 : 1, bottomLeadingRadius: i == 0 ? 5 : 1,
                                       bottomTrailingRadius: i == segments - 1 ? 5 : 1, topTrailingRadius: i == segments - 1 ? 5 : 1)
                    .fill(i < on ? color : off)
            }
        }
        .frame(height: height)
        .overlay(alignment: .leading) {
            if let m = marker {
                GeometryReader { geo in
                    Rectangle().fill(markerColor)
                        .frame(width: 2, height: 15)
                        .offset(x: geo.size.width * CGFloat(m) / 100 - 1, y: -3)
                }
            }
        }
    }
}

// MARK: - AGY: Antigravity quota

struct AntigravityPanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let t = model.theme
        if let u = model.antigravity {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(u.groups.prefix(2).enumerated()), id: \.offset) { _, g in
                    HStack(spacing: 12) {
                        if let w = g.session {
                            UsageMeter(model: model, label: g.weekly == nil ? g.name : "\(g.name) 5H",
                                       used: w.used, resetsAt: w.resetsAt, length: w.length, weekly: false)
                        }
                        if let w = g.weekly {
                            UsageMeter(model: model, label: "\(g.name) WK", used: w.used, resetsAt: w.resetsAt, length: w.length, weekly: true)
                        }
                    }
                }
                if let err = model.antigravityError {
                    let age = duration(model.now.timeIntervalSince(u.fetchedAt))
                    Text(err == .notRunning ? "ANTIGRAVITY CLOSED · CACHED \(age) AGO" : "NO QUOTA RESPONSE · CACHED \(age) AGO")
                        .font(lfont(10)).tracking(0.8).foregroundColor(t("dim")).lineLimit(1)
                }
            }
        }
    }
}

// MARK: - MEDIA › AUDIO: Spotify now playing

struct SpotifyPanel: View {
    @ObservedObject var model: Model

    var body: some View {
        let t = model.theme
        if let s = model.spotify {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title.uppercased())
                            .font(lfont(16)).foregroundColor(s.state == .playing ? t("accent") : t("text"))
                            .lineLimit(1).truncationMode(.tail)
                        Text([s.artist, s.album].filter { !$0.isEmpty }.joined(separator: " · ").uppercased())
                            .font(lfont(12)).tracking(0.6).foregroundColor(t("dim"))
                            .lineLimit(1).truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The buttons are drawn by a small clickable window laid over this spot (AudioControls.swift),
                    // because the panel itself lets every click through to the desktop.
                    AudioControlsSlot()
                }
                if model.cfg.spotifyAnalyzer {
                    SpectrumBars(spectrum: model.spectrum, theme: t, paused: s.state != .playing)
                        .padding(.top, 4)
                }
                // Ticks every second while playing, so the playhead moves between Spotify's notifications.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    progress(s, now: s.state == .playing ? context.date : s.readAt, t: t)
                }
                .padding(.top, 2)
            }
        }
    }

    private func progress(_ s: SpotifyTrack, now: Date, t: Theme) -> some View {
        let elapsed = s.elapsed(at: now)
        let percent: Double? = {
            guard let elapsed, let length = s.length else { return nil }
            return elapsed / max(length, 1) * 100
        }()
        return HStack(spacing: 8) {
            Text(s.state == .playing ? "PLAYING" : "PAUSED")
                .font(lfont(11)).tracking(0.9)
                .foregroundColor(model.spotifyError != nil ? t("warn") : t("labelHi"))
                .fixedSize()
            Meter(percent: percent ?? 0, color: t("meterOk"), off: t("dim").opacity(0.28), segments: 20)
            Text("\(trackTime(elapsed)) / \(trackTime(s.length))")
                .font(lfont(11)).foregroundColor(t("dim")).fixedSize()
        }
    }
}

/// 3:07, or 1:02:45 for long tracks; "–:––" when unknown.
func trackTime(_ seconds: TimeInterval?) -> String {
    guard let seconds, seconds.isFinite, seconds >= 0 else { return "–:––" }
    let s = Int(seconds)
    return s >= 3600 ? "\(s / 3600):\(p2(s % 3600 / 60)):\(p2(s % 60))" : "\(s / 60):\(p2(s % 60))"
}

// MARK: - 04 Agenda

struct RowKind: LayoutValueKey { static let defaultValue = 0 } // 0 event, 1 day header

/// Stacks rows top-down and drops any that would cross the bottom edge, plus a trailing header left without events.
struct FitColumn: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 300
        let natural = subviews.reduce(CGFloat(0)) { $0 + $1.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }
        return CGSize(width: w, height: proposal.height ?? natural)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = bounds.width
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }
        var visible = 0
        var used: CGFloat = 0
        for h in heights {
            if used + h > bounds.height + 0.5 { break }
            used += h
            visible += 1
        }
        while visible > 0 && subviews[visible - 1][RowKind.self] == 1 { visible -= 1 }
        var y = bounds.minY
        for (i, sv) in subviews.enumerated() {
            let size = ProposedViewSize(width: w, height: heights[i])
            if i < visible {
                sv.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: size)
                y += heights[i]
            } else {
                sv.place(at: CGPoint(x: bounds.minX, y: bounds.maxY + 10_000), anchor: .topLeading, proposal: size)
            }
        }
    }
}

struct AgendaPanel: View {
    @ObservedObject var model: Model

    private enum Row: Identifiable {
        case header(day: Date, label: String, today: Bool)
        case empty
        case event(AgendaEvent)

        var id: String {
            switch self {
            case .header(let day, _, _): return "h-\(day.timeIntervalSince1970)"
            case .empty: return "empty"
            case .event(let e): return "e-\(e.id)"
            }
        }
    }

    var body: some View {
        let t = model.theme
        switch model.calendarStatus {
        case .fullAccess:
            FitColumn {
                ForEach(rows()) { row in
                    switch row {
                    case .header(let day, let label, let today):
                        header(day: day, label: label, color: today ? t("ruleToday") : t("ruleDay"), t: t)
                            .layoutValue(key: RowKind.self, value: 1)
                    case .empty:
                        Text("NO FURTHER ENGAGEMENTS").font(lfont(13)).tracking(1).foregroundColor(t("dim"))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
                    case .event(let e):
                        eventRow(e, t: t)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        case .notDetermined:
            Text("AWAITING CALENDAR ACCESS · ALLOW IT WHEN MACOS ASKS").font(lfont(13)).foregroundColor(t("warn"))
        default:
            VStack(alignment: .leading, spacing: 3) {
                Text("NO CALENDAR ACCESS").font(lfont(14)).foregroundColor(t("warn"))
                Text("SYSTEM SETTINGS › PRIVACY & SECURITY › CALENDARS › READY ROOM").font(lfont(11)).foregroundColor(t("dim"))
            }
        }
    }

    private func rows() -> [Row] {
        let now = model.now
        var out: [Row] = []
        var lastDay: Date?
        let today = startOfDay(now)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        func label(_ d: Date) -> String {
            if sameDay(d, today) { return "TODAY" }
            if sameDay(d, tomorrow) { return "TOMORROW" }
            return "\(dow(d)) \(parts(d).day ?? 0)"
        }
        if model.events.first.map({ !sameDay(max($0.start, now), today) }) ?? true {
            out.append(.header(day: today, label: "TODAY", today: true))
            out.append(.empty)
            lastDay = today
        }
        for e in model.events {
            let day = startOfDay(max(e.start, now))
            if lastDay != day {
                out.append(.header(day: day, label: label(day), today: sameDay(day, today)))
                lastDay = day
            }
            out.append(.event(e))
        }
        return out
    }

    private func header(day: Date, label: String, color: Color, t: Theme) -> some View {
        HStack(spacing: 8) {
            Text(label).font(lfont(17)).tracking(0.9).foregroundColor(color).fixedSize()
            RoundedRectangle(cornerRadius: 3).fill(color).frame(height: 6)
            if let fc = model.dayForecast(day), fc.hi.isFinite, fc.lo.isFinite {
                HStack(spacing: 4) {
                    Image(systemName: Weather.symbol(fc.code)).font(.system(size: 10))
                    Text("\(Int(fc.hi.rounded()))°/\(Int(fc.lo.rounded()))°").font(lfont(12))
                }
                .foregroundColor(t("dim")).fixedSize()
            }
        }
        .padding(.top, 6).padding(.bottom, 4)
    }

    private func eventRow(_ e: AgendaEvent, t: Theme) -> some View {
        let now = model.now
        let isNow = !e.allDay && e.start <= now && e.end > now
        let isNext = model.nextEvent?.id == e.id
        let join = model.isJoinable(e)
        let pillRole = isNow ? "pillNow" : isNext ? "pillNext" : e.allDay ? "pillAllDay" : "pill"
        let h24 = model.cfg.hour24
        let tentative = e.rsvp == .tentative || e.rsvp == .pending

        return HStack(spacing: 8) {
            LPill(theme: t, label: join ? "JOIN" : e.allDay ? "ALL" : hhmm(e.start, h24),
                  role: pillRole, height: 20, width: 54)
                .modifier(Pulse(active: join, low: 0.35, period: 0.5))
            Text(e.title.isEmpty ? "(NO TITLE)" : e.title.uppercased())
                .font(lfont(15)).italic(tentative)
                .foregroundColor(isNow ? t("accent") : t("text"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !e.allDay {
                Text("\(hhmm(e.start, h24))–\(hhmm(e.end, h24))").font(lfont(12)).foregroundColor(t("dim")).fixedSize()
            }
        }
        .frame(height: 25)
    }
}
