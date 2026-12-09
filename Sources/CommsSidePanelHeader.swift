import SwiftUI

// The side panel's top frame: her name, state and hotkey, how long the channel has been open, the away teams,
// and a data cascade, over a bar whose left end hides the panel or pops her back out to the flyout. Its elbow
// curves down into that bar; a 10-pt divider separates it from the main frame below.

struct CommsPanelHeader: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let missions: MissionControl
    let debrief: DebriefModel
    let hour24: Bool
    let rail: CGFloat
    let stardate: String

    var body: some View {
        let t = theme
        let name = comms.config.name
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railTop"), code: "01",
                 railCode: CommsSidePanelChrome.headerCode(opened: comms.channelOpened), bottom: true,
                 segments: CommsSidePanelChrome.headerBar(name: name),
                 barCaps: [RSectionCap(label: "HIDE") { comms.hide() },
                           RSectionCap(label: "◂ POP OUT") { comms.switchDisplay(to: .flyout) }],
                 cornerTop: true) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 12) {
                    Text(name.uppercased()).font(lfont(64)).foregroundColor(t("accent")).lineLimit(1).fixedSize()
                    LPill(theme: t, label: comms.state.label, role: commsRole(comms.state), height: 24)
                        .fixedSize()
                    Spacer(minLength: 0)
                    if let hint = comms.hotkeyHint {
                        Text(hint).font(lfont(13)).tracking(0.8).foregroundColor(t("labelHi")).fixedSize()
                    }
                }
                .frame(height: 64)
                Text(channelLine).font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi")).lineLimit(1)
                DaxAwayReadout(theme: t, missions: missions, debrief: debrief, opened: comms.channelOpened,
                               exchanges: comms.exchangeCount, stardate: stardate)
            }
        }
    }

    private var channelLine: String {
        guard let opened = comms.channelOpened else { return "NO EXCHANGES YET" }
        let n = comms.exchangeCount
        return "SINCE \(clockText(opened, hour24)) · \(n) \(n == 1 ? "EXCHANGE" : "EXCHANGES")"
    }
}

/// "5 AWAY TEAMS · 1 DEBRIEF OPEN" and the cascade under it, in a view of their own so only they redraw as
/// missions change.
private struct DaxAwayReadout: View {
    let theme: Theme
    @ObservedObject var missions: MissionControl
    @ObservedObject var debrief: DebriefModel
    let opened: Date?
    let exchanges: Int
    let stardate: String

    var body: some View {
        let t = theme
        let cards = missions.missions
        let rows = CommsSidePanelChrome.cascadeRows(missionIDs: cards.map(\.id), opened: opened, exchanges: exchanges,
                                                    live: cards.filter(\.status.isLive).count, stardate: stardate)
        VStack(alignment: .leading, spacing: 8) {
            Text(CommsSidePanelChrome.awayTeamsLine(teams: cards.count, debriefsOpen: debrief.openID == nil ? 0 : 1))
                .font(lfont(16)).tracking(0.8).foregroundColor(t("text")).lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    Text(row)
                        .font(lfont(11, 600).monospacedDigit()).tracking(1.54).lineLimit(1)
                        .foregroundColor(t(i < 2 ? "info" : "numeral"))
                        .frame(height: 14)
                }
            }
        }
    }
}
