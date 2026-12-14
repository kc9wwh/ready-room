import SwiftUI

// The weather bulletin flyout UI: shares FlyoutGrow and TodoPanelFrame with TASKS, COMMS, and ON DECK.
// Uses ScrollView without visible scrollbars so long NWS bulletins stay clean and scrollable.

struct WeatherAlertFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: WeatherAlertFlyoutState
    @ObservedObject var audio: WeatherAudioPlayer
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { _ in
            let s = state.scale
            let r = state.panelRect
            ZStack(alignment: .topLeading) {
                Color.clear
                if state.drawn, let alert = state.current {
                    let arm = TodoArm.make(connector: state.connector, anchorY: state.anchorY, panelMinY: r.minY, scale: s)
                    WeatherAlertPane(model: model, state: state, audio: audio, alert: alert, arm: arm)
                        .flyoutScaled(size: r.size, scale: s)
                        .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s,
                                             armLength: arm.length * s))
                }
            }
            .animation(.easeOut(duration: FlyoutWindow.growDuration), value: state.drawn)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

struct WeatherAlertPane: View {
    @ObservedObject var model: Model
    @ObservedObject var state: WeatherAlertFlyoutState
    @ObservedObject var audio: WeatherAudioPlayer
    let alert: WxAlert
    var arm: TodoArm? = nil

    private var footerText: String {
        let office = WeatherBulletin.shortOffice(alert.senderName)
        let awips = alert.awipsID.isEmpty ? WeatherBulletin.railCode(alert) : alert.awipsID.uppercased()
        switch audio.state {
        case .tone(let id) where id == alert.id:
            return "NWR ATTENTION TONE · 1050 HZ"
        case .speaking(let id) where id == alert.id:
            return "NWR BRIEFING · READING \(awips)"
        case .paused(let id) where id == alert.id:
            return "NWR BRIEFING PAUSED · \(awips)"
        default:
            if state.expired { return "\(office) · EXPIRED" }
            if let exp = WeatherBulletin.expiresDate(alert) {
                return "\(office) · EXPIRES \(WeatherBulletin.timeText(exp, hour24: model.cfg.hour24))"
            }
            return office
        }
    }

    var body: some View {
        let t = model.theme
        let role = WeatherBulletin.severityRole(alert)
        let condHex = t.hexValue(role)
        let railPanel = TodoRailPanel(code: WeatherBulletin.railCode(alert), label: "WX", hex: condHex)

        TodoPanelFrame(theme: t, cfg: model.cfg, title: alert.event.uppercased(), footer: footerText,
                       arm: arm, contentShown: state.phase == .open, railOverride: condHex,
                       railPanels: [railPanel], close: { state.close() }) {
            VStack(alignment: .leading, spacing: 7) {
                if state.alerts.count > 1 {
                    alertTabs(t)
                }
                metadataBlock(t, role: role)
                audioBar(t)
                LRule(theme: t)
                bulletinScroll(t, role: role)
            }
        }
    }

    // MARK: Multi-alert tabs

    private func alertTabs(_ t: Theme) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(state.alerts.enumerated()), id: \.offset) { i, item in
                let active = item.id == alert.id
                let role = active ? WeatherBulletin.severityRole(item) : "pillAllDay"
                let fill = t.hexValue(role)
                Button { state.select(item.id) } label: {
                    Text("\(i + 1) · \(item.event.uppercased())")
                        .font(lfont(12, 700)).tracking(0.7).lineLimit(1).truncationMode(.tail)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .lcarsFill(t, fill, lit: active,
                                   LSegmentShape(first: i == 0, last: i == state.alerts.count - 1, radius: 11))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
            }
        }
    }

    // MARK: Telemetry metadata

    private func metadataBlock(_ t: Theme, role: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                LPill(theme: t, label: alert.severity, role: role, height: 18)
                if !alert.urgency.isEmpty {
                    LPill(theme: t, label: alert.urgency, role: "pillNext", height: 18)
                }
                if !alert.certainty.isEmpty {
                    LPill(theme: t, label: alert.certainty, role: "pill", height: 18)
                }
                Spacer(minLength: 4)
                Text(WeatherBulletin.codeBadge(alert))
                    .font(lfont(11, 600)).tracking(0.8)
                    .foregroundColor(t("labelHi"))
                    .lineLimit(1).fixedSize()
            }

            HStack(spacing: 8) {
                timeReadout(t)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !alert.senderName.isEmpty {
                    Text(alert.senderName.uppercased())
                        .font(lfont(11)).tracking(0.75)
                        .foregroundColor(t("labelHi"))
                        .lineLimit(1).truncationMode(.tail)
                }
            }
        }
    }

    private func timeReadout(_ t: Theme) -> Text {
        let h24 = model.cfg.hour24
        let issued = WeatherBulletin.issuedDate(alert).map { WeatherBulletin.timeText($0, hour24: h24) }
        let expires = WeatherBulletin.expiresDate(alert).map { WeatherBulletin.timeText($0, hour24: h24) }

        var parts: [Text] = []
        if let issued {
            parts.append(Text("ISSUED ").foregroundColor(t("labelHi")) + Text(issued).foregroundColor(t("text")))
        }
        if state.expired {
            parts.append(Text("EXPIRED").foregroundColor(t("warn")))
        } else if let expires {
            parts.append(Text("EXPIRES ").foregroundColor(t("labelHi")) + Text(expires).foregroundColor(t("text")))
        }
        guard let first = parts.first else {
            return Text("ACTIVE BULLETIN").font(lfont(11, 600)).tracking(0.75).foregroundColor(t("labelHi"))
        }
        let combined = parts.dropFirst().reduce(first) { acc, next in
            acc + Text(" · ").foregroundColor(t("labelHi")) + next
        }
        return combined.font(lfont(11, 600)).tracking(0.75)
    }

    // MARK: Broadcast audio controls

    private func audioBar(_ t: Theme) -> some View {
        HStack(spacing: 8) {
            audioGroup(t)
            Button { audio.toneEnabled.toggle() } label: {
                HStack(spacing: 5) {
                    LIndicator(theme: t, lit: audio.toneEnabled, size: 10)
                    Text("1050 HZ TONE")
                        .font(lfont(11, 700)).tracking(0.7)
                        .foregroundColor(t("labelHi"))
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
            .help("Play a brief 1050 Hz attention tone before reading")

            Spacer(minLength: 4)
            audioStatus(t)
        }
    }

    private func audioGroup(_ t: Theme) -> some View {
        let items: [LGroupItem]
        switch audio.state {
        case .tone(let id) where id == alert.id:
            items = [LGroupItem("■ STOP", role: "warn", alwaysLit: true) { audio.stop() }]
        case .speaking(let id) where id == alert.id:
            items = [
                LGroupItem("II PAUSE", role: "pillNext", alwaysLit: true) { audio.togglePause() },
                LGroupItem("■ STOP", role: "pillNow", alwaysLit: true) { audio.stop() },
            ]
        case .paused(let id) where id == alert.id:
            items = [
                LGroupItem("▶ RESUME", role: "pillNow", alwaysLit: true) { audio.togglePause() },
                LGroupItem("■ STOP", role: "pill", alwaysLit: true) { audio.stop() },
            ]
        default:
            items = [LGroupItem("▶ READ BULLETIN", role: "pillNow", alwaysLit: true) { audio.play(alert: alert) }]
        }
        return LGroup(theme: t, items: items, height: 22).fixedSize()
    }

    @ViewBuilder
    private func audioStatus(_ t: Theme) -> some View {
        switch audio.state {
        case .tone(let id) where id == alert.id:
            HStack(spacing: 5) {
                WeatherAudioEq(color: t("info"))
                Text("1050 HZ TONE").font(lfont(11, 600)).tracking(0.75).foregroundColor(t("info"))
            }
            .fixedSize()
        case .speaking(let id) where id == alert.id:
            HStack(spacing: 5) {
                WeatherAudioEq(color: t("info"))
                Text("READING…").font(lfont(11, 600)).tracking(0.75).foregroundColor(t("info"))
            }
            .fixedSize()
        case .paused(let id) where id == alert.id:
            Text("PAUSED").font(lfont(11, 600)).tracking(0.75).foregroundColor(t("warn")).fixedSize()
        default:
            EmptyView()
        }
    }

    // MARK: Scrollable bulletin

    private func bulletinScroll(_ t: Theme, role: String) -> some View {
        let headline = !alert.nwsHeadline.isEmpty ? alert.nwsHeadline : alert.headline
        let blocks = WeatherBulletin.parseBlocks(alert.description)
        let instructions = WeatherBulletin.reflow(alert.instruction)
        let hasBody = !headline.isEmpty || !blocks.isEmpty || !instructions.isEmpty || !alert.areaDesc.isEmpty

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                if !headline.isEmpty {
                    Text(headline.uppercased())
                        .font(lfont(16)).tracking(0.55)
                        .foregroundColor(WeatherBulletin.isRed(alert) ? t("alert") : t("accent"))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block, t: t)
                }

                if !instructions.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RECOMMENDED ACTION")
                            .font(lfont(12, 700)).tracking(0.9)
                            .foregroundColor(t(role))
                        ForEach(Array(instructions.enumerated()), id: \.offset) { _, para in
                            Text(para)
                                .font(lfont(15)).tracking(0.25)
                                .foregroundColor(t("text"))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.leading, 9)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(t(role)).frame(width: 3)
                    }
                }

                if !alert.areaDesc.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("AFFECTED AREAS")
                            .font(lfont(12, 700)).tracking(0.9)
                            .foregroundColor(t("labelHi"))
                        Text(alert.areaDesc)
                            .font(lfont(13)).tracking(0.35)
                            .foregroundColor(t("dim"))
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }

                if !hasBody {
                    Text("NO ADDITIONAL DETAILS PROVIDED BY NWS.")
                        .font(lfont(13)).tracking(0.8).foregroundColor(t("dim"))
                }
            }
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(alert.id)
        .scrollIndicators(.never)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: WeatherBulletinBlock, t: Theme) -> some View {
        if let label = block.label, !label.isEmpty {
            let labelText = Text(label.uppercased()).font(lfont(12, 700)).tracking(0.85).foregroundColor(t("info"))
            let bodyText = Text("  " + block.text).font(lfont(15)).tracking(0.25).foregroundColor(t("text"))
            (labelText + bodyText)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } else {
            Text(block.text)
                .font(lfont(15)).tracking(0.25)
                .foregroundColor(t("text"))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

/// Four animated equalizer bars driven by `TimelineView` (avoiding SwiftUI state property wrappers).
private struct WeatherAudioEq: View {
    let color: Color

    private let offsets: [Double] = [0.0, 1.1, 2.2, 0.7]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: false)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate * 6.5
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let norm = 0.5 + 0.5 * sin(t + offsets[i])
                    RoundedRectangle(cornerRadius: 1)
                        .fill(color)
                        .frame(width: 3, height: 3 + 9 * norm)
                        .opacity(0.55 + 0.45 * norm)
                }
            }
            .frame(height: 12, alignment: .bottom)
        }
    }
}
