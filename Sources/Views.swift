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

/// The concave fill where a horizontal bar meets the rail.
struct InnerCorner: Shape {
    let top: Bool
    func path(in r: CGRect) -> Path {
        let k: CGFloat = 0.5523, w = r.width, h = r.height
        var p = Path()
        if top {
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + w, y: r.minY))
            p.addCurve(to: CGPoint(x: r.minX, y: r.minY + h),
                       control1: CGPoint(x: r.minX + w * (1 - k), y: r.minY),
                       control2: CGPoint(x: r.minX, y: r.minY + h * (1 - k)))
        } else {
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + w, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.minX, y: r.minY),
                       control1: CGPoint(x: r.minX + w * (1 - k), y: r.maxY),
                       control2: CGPoint(x: r.minX, y: r.minY + h * k))
        }
        p.closeSubpath()
        return p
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

// MARK: - Frame section: rail on the left, optional elbow bars, content on the right

struct LSection<Content: View>: View {
    let theme: Theme
    let railWidth: CGFloat
    let railHex: String
    let code: String
    var sub: String? = nil
    var subHex: String? = nil
    var top = false
    var bottom = false
    var barHex: String? = nil
    var barText = ""
    var barRight: String? = nil
    /// Optional 20 pt top bar extending right from the section's rail block (used by MEDIA).
    var topBarText: String? = nil
    var pulse = false
    /// Zeroes inner padding so content meets the rail and bottom bar flush (used by MEDIA's VIDEO view).
    var flush = false
    /// Tabs under the code on the rail (MEDIA's AUDIO / VIDEO); the elbow moves to a block below them.
    var tabs: [RailTab] = []
    @ViewBuilder let content: Content

    private var elbow: CGFloat { LCARSMetrics.elbow }

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: railWidth)
            VStack(spacing: 0) {
                if top {
                    bar(text: barText, right: barRight)
                } else if let topBarText {
                    bar(text: topBarText, right: nil)
                }
                content
                    .padding(.top, flush ? 0 : (top ? 10 : 6))
                    .padding(.bottom, flush ? 0 : (bottom ? 10 : 6))
                    .padding(.leading, flush ? 0 : 14)
                    .padding(.trailing, flush ? 0 : 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .modifier(Halo())
                    .overlay(alignment: .topLeading) {
                        if top && !theme.outline { InnerCorner(top: true).fill(Color(hex: barHex ?? railHex)).frame(width: LCARSSpec.innerCorner, height: LCARSSpec.innerCorner) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if bottom && !theme.outline { InnerCorner(top: false).fill(Color(hex: barHex ?? railHex)).frame(width: LCARSSpec.innerCorner, height: LCARSSpec.innerCorner) }
                    }
                if bottom { bar(text: barText, right: barRight) }
            }
        }
        .frame(minHeight: MediaSection.railMinHeight(tabs: tabs.count, elbow: elbow))
        .background(alignment: .leading) { rail.frame(width: railWidth) }
    }

    private var rail: some View {
        VStack(spacing: LCARSSpec.panelGap) {
            if let sub, bottom { subBlock(sub) }
            if tabs.isEmpty { codeBlock } else { tabbedRail }
            if let sub, !bottom { subBlock(sub) }
        }
    }

    private var codeBlock: some View {
        Text(code)
            .font(lfont(13, 600)).tracking(0.8).lineLimit(1)
            .padding(.horizontal, 8)
            .padding(bottom ? .top : .bottom, 4)
            .frame(maxWidth: .infinity, minHeight: 24, maxHeight: .infinity, alignment: bottom ? .topTrailing : .bottomTrailing)
            .surface(theme, railHex, UnevenRoundedRectangle(topLeadingRadius: top ? elbow : 0, bottomLeadingRadius: bottom ? elbow : 0,
                                                           bottomTrailingRadius: 0, topTrailingRadius: 0))
            .modifier(Pulse(active: pulse, low: 0.55))
    }

    /// The code in a short block, the tabs, then an empty block that carries the elbow.
    private var tabbedRail: some View {
        VStack(spacing: MediaSection.gap) {
            Text(code)
                .font(lfont(13, 600)).tracking(0.8).lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: MediaSection.codeHeight, maxHeight: MediaSection.codeHeight, alignment: .trailing)
                .surface(theme, railHex, UnevenRoundedRectangle(topLeadingRadius: top ? elbow : 0, bottomLeadingRadius: 0,
                                                               bottomTrailingRadius: 0, topTrailingRadius: 0))
            VStack(spacing: MediaSection.gap) {
                ForEach(tabs) { tab in
                    Text(tab.label)
                        .font(lfont(12, 600)).tracking(0.6).lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: MediaSection.tabHeight, maxHeight: MediaSection.tabHeight, alignment: .trailing)
                        .surface(theme, theme.hexValue(tab.active ? tab.activeHex : "pill"))
                }
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: RailTabsFrame.self, value: g.frame(in: .named(RootView.space)))
            })
            Color.clear
                .frame(maxWidth: .infinity, minHeight: bottom ? elbow : 0, maxHeight: .infinity)
                .surface(theme, railHex, UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: bottom ? elbow : 0,
                                                               bottomTrailingRadius: 0, topTrailingRadius: 0))
        }
        .modifier(Pulse(active: pulse, low: 0.55))
    }

    private func subBlock(_ text: String) -> some View {
        Text(text)
            .font(lfont(12, 600))
            .padding(.horizontal, 8).padding(.bottom, 3)
            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22, alignment: .bottomTrailing)
            .surface(theme, subHex ?? theme.hexValue("cap"))
    }

    private func bar(text: String, right: String?) -> some View {
        let hex = barHex ?? railHex
        return HStack(spacing: 4) {
            Text(text)
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(theme, hex)
            if let right {
                Text(right)
                    .font(lfont(13, 600)).tracking(1).lineLimit(1).fixedSize()
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity)
                    .surface(theme, hex)
            }
            Color.clear.frame(width: LCARSSpec.capMinWidth)
                .surface(theme, theme.hexValue("cap"),
                         UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: LCARSMetrics.capRadius, topTrailingRadius: LCARSMetrics.capRadius))
        }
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

        VStack(spacing: LCARSSpec.panelGap) {
            LSection(theme: t, railWidth: rw, railHex: alertHex ?? t.hexValue("railTop"), code: "01", top: true,
                     barText: isRed ? "RED ALERT" : alertHex != nil ? "CONDITION AMBER" : "OPERATIONS",
                     barRight: cfg.registry, pulse: isRed) {
                ChronoPanel(model: model)
            }
            .fixedSize(horizontal: false, vertical: true)

            if cfg.atmosEnabled {
                LSection(theme: t, railWidth: rw, railHex: isRed ? t.hexValue("alert") : (alertHex ?? t.hexValue("railAtmos")),
                         code: "ATMOS", pulse: isRed) {
                    AtmosPanel(model: model)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            if cfg.claudeEnabled {
                LSection(theme: t, railWidth: rw, railHex: t.hexValue("railCore"), code: "CLAUDE") {
                    ClaudePanel(model: model)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            if model.showAntigravity {
                LSection(theme: t, railWidth: rw, railHex: t.hexValue("cap"), code: "AGY") {
                    AntigravityPanel(model: model)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            if model.showComms {
                // Below the AI agents, above the agenda. The TALK button and status are drawn by CommsSlotWindow over
                // this section's slot.
                LSection(theme: t, railWidth: rw, railHex: t.hexValue("railCore"), code: "COMMS") {
                    CommsSlot()
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            // The last section carries the bottom elbow and the stardate bar.
            let media = model.showMedia
            let tasks = model.showTasks
            let stardateBar = "STARDATE \(stardate(model.now))"
            LSection(theme: t, railWidth: rw, railHex: t.hexValue("railAgenda"), code: "AGENDA",
                     sub: "04", subHex: t.hexValue("subAgenda"), bottom: !media && !tasks,
                     barHex: t.hexValue("railAgenda"), barText: stardateBar, barRight: "READY ROOM") {
                AgendaPanel(model: model)
            }
            .frame(maxHeight: .infinity)

            if tasks {
                // The rows are drawn by TodoRowsWindow over this section's slot.
                LSection(theme: t, railWidth: rw, railHex: t.hexValue("railCore"), code: "TASKS", bottom: !media,
                         barText: stardateBar, barRight: "READY ROOM") {
                    TodoSlot(model: model)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            if media {
                // No barHex: the elbow and stardate bar take the rail's color, as the agenda's do.
                // The AUDIO / VIDEO (and DECK in VIDEO mode) tabs are drawn here; MediaTabsWindow takes their clicks.
                let tabs = [
                    RailTab(label: "AUDIO", active: cfg.media == .audio),
                    RailTab(label: "VIDEO", active: cfg.media == .video),
                ] + (cfg.media == .video ? [RailTab(label: "DECK", active: model.deckOpen, activeHex: "pillNext")] : [])
                LSection(theme: t, railWidth: rw, railHex: t.hexValue("railAtmos"), code: "MEDIA", bottom: true,
                         barText: stardateBar, barRight: "READY ROOM",
                         topBarText: cfg.media == .video ? "PLEX" : "SPOTIFY", flush: true, tabs: tabs) {
                    MediaPanel(model: model)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundColor(t("text"))
        .padding(PanelBackdrop.inset(cfg))
        .background { PanelBackdrop(cfg: cfg, elbow: LCARSMetrics.elbow, legacyRadius: 40) }
        .coordinateSpace(name: RootView.space)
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
        let date = "\(dow(now)) \(p2(c.day ?? 1)) \(MON[max(0, (c.month ?? 1) - 1)]) "

        HStack(alignment: .center, spacing: 12) {
            Text(clockText(now, model.cfg.hour24))
                .font(lfont(44)).tracking(0.8).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                (Text(date).foregroundColor(t("accent")) + Text(String(c.year ?? 0)).foregroundColor(t("dim")))
                    .font(lfont(15)).tracking(0.9).lineLimit(1)
                if let cur = model.currentEvent {
                    Text("IN PROGRESS · \(duration(cur.end.timeIntervalSince(now))) LEFT")
                        .font(lfont(10)).tracking(1).foregroundColor(t("dim")).lineLimit(1)
                    Text(cur.title.uppercased()).font(lfont(14)).foregroundColor(t("accent")).lineLimit(1)
                } else if let next = model.nextEvent {
                    Text("NEXT · T-\(duration(next.start.timeIntervalSince(now)))")
                        .font(lfont(10)).tracking(1).foregroundColor(t("dim")).lineLimit(1)
                    Text(next.title.uppercased()).font(lfont(14)).foregroundColor(t("info")).lineLimit(1)
                } else {
                    Text("NO SCHEDULED ENGAGEMENTS").font(lfont(14)).foregroundColor(t("dim")).lineLimit(1)
                }
            }
            .padding(.leading, 8)
            .overlay(alignment: .leading) { Rectangle().fill(t("line")).frame(width: 3) }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - ATMOS: compact weather strip

struct AtmosPanel: View {
    @ObservedObject var model: Model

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
            let reads: [(String, String)] = [
                ("HUM", "\(humidity ?? "–")%"),
                ("WIND", wind + (gust.map { " G\($0)" } ?? "")),
                ("RAIN", rain ?? "–"),
            ] + (feels.map { [("FEELS", "\(Int($0.rounded()))°")] } ?? [])
            let hours = Array((f?.hours ?? []).filter { $0.at > now }.prefix(cfg.atmosHours))

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 10) {
                    HStack(alignment: .top, spacing: 1) {
                        Text(temp.map { "\(Int($0.rounded()))" } ?? "–").font(lfont(38))
                        Text("°").font(lfont(16)).foregroundColor(t("info"))
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: Weather.symbol(f?.code, day: f?.isDay ?? true)).font(.system(size: 13))
                            Text((f?.code.flatMap { Weather.wmo[$0] } ?? "").uppercased()).font(lfont(15))
                            if let hi, let lo, hi.isFinite, lo.isFinite {
                                Text("H \(Int(hi.rounded()))° L \(Int(lo.rounded()))°").font(lfont(12)).foregroundColor(t("text"))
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
                            HStack(spacing: 3) {
                                Text(p2(parts(h.at).hour ?? 0)).font(lfont(10)).foregroundColor(t("dim"))
                                Image(systemName: Weather.symbol(h.code, day: h.isDay)).font(.system(size: 9)).foregroundColor(t("info"))
                                Text("\(Int(h.temp.rounded()))°").font(lfont(12))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                            .overlay(alignment: .top) { Rectangle().fill(t("lineDim")).frame(height: 3) }
                        }
                    }
                }
                statusLine(t: t, s: s, now: now)
            }
        }
    }

    /// "HUM 86%  ·  WIND CALM G9  ·  …" with labels dimmed and values bright.
    private func readout(_ reads: [(String, String)], t: Theme) -> Text {
        var out = Text("")
        for (i, r) in reads.enumerated() {
            if i > 0 { out = out + Text("  ·  ") }
            out = out + Text(r.0 + " ") + Text(r.1).foregroundColor(t("text"))
        }
        return out
    }

    @ViewBuilder
    private func statusLine(t: Theme, s: StationReading?, now: Date) -> some View {
        switch model.condition {
        case .red(let text):
            Text("▲ " + text).font(lfont(10)).tracking(0.8).foregroundColor(t("alert")).lineLimit(1)
                .modifier(Pulse(active: true, low: 0.35, period: 0.6))
        case .amber(let text):
            Text("▲ " + text).font(lfont(10)).tracking(0.8).foregroundColor(t("warn")).lineLimit(1)
        case .nominal:
            if let s {
                let stale = s.epoch.map { now.timeIntervalSince1970 - $0 > 900 } ?? false
                Text("\(s.title.uppercased()) · DATA \(s.dataTime.isEmpty ? "–" : s.dataTime) · \(stale ? "STALE" : "NOMINAL")")
                    .font(lfont(10)).tracking(0.8).foregroundColor(stale ? t("warn") : t("dim")).lineLimit(1)
            } else {
                Text("OPEN-METEO · NOMINAL").font(lfont(10)).tracking(0.8).foregroundColor(t("dim")).lineLimit(1)
            }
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
        case .rateLimited?: return "USAGE ENDPOINT BUSY (429) · RETRY \(retryAt)"
        case .http(let code)?: return code == 401 || code == 403 ? "TOKEN REFUSED · RUN /LOGIN IN CLAUDE CODE" : "LINK FAULT · HTTP \(code)"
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
                Text("\(Int(used.rounded()))%").font(lfont(17)).foregroundColor(color).fixedSize()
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
        .frame(height: 9)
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
                    SpectrumBars(spectrum: model.spectrum, theme: t)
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
                .foregroundColor(s.state == .playing ? t("labelHi") : t("warn"))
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
            Text(label).font(lfont(15, 600)).tracking(0.9).foregroundColor(color).fixedSize()
            RoundedRectangle(cornerRadius: 2).fill(color).frame(height: 4)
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
            Text(join ? "JOIN" : e.allDay ? "ALL" : hhmm(e.start, h24))
                .font(lfont(14, 600))
                .padding(.trailing, 6)
                .frame(width: 52, height: 21, alignment: .trailing)
                .surface(t, t.hexValue(pillRole),
                         UnevenRoundedRectangle(topLeadingRadius: 11, bottomLeadingRadius: 11, bottomTrailingRadius: 4, topTrailingRadius: 4),
                         solid: isNow)
                .modifier(Pulse(active: join, low: 0.35, period: 0.5))
            Text(e.title.isEmpty ? "(NO TITLE)" : e.title.uppercased())
                .font(lfont(16)).italic(tentative)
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
