import SwiftUI

// The side panel's top frame: her name, state and hotkey, how long the channel has been open, the away teams,
// and the Slack readout, over a bar whose left end hides the panel or pops her back out to the flyout. Its elbow
// curves down into that bar; a 10-pt divider separates it from the main frame below.

struct CommsPanelHeader: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let missions: MissionControl
    let debrief: DebriefModel
    let slack: SlackModel
    let onSlackDock: () -> Void
    let hour24: Bool
    let rail: CGFloat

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
                DaxAwayReadout(theme: t, missions: missions, debrief: debrief, slack: slack, onSlackDock: onSlackDock)
            }
        }
    }

    private var channelLine: String {
        guard let opened = comms.channelOpened else { return "NO EXCHANGES YET" }
        let n = comms.exchangeCount
        return "SINCE \(clockText(opened, hour24)) · \(n) \(n == 1 ? "EXCHANGE" : "EXCHANGES")"
    }
}

/// "5 AWAY TEAMS · 1 DEBRIEF OPEN" and the Slack readout under it, in a view of their own so only they
/// redraw as missions change. The readout is its own view again, so a new Slack count redraws two lines.
private struct DaxAwayReadout: View {
    let theme: Theme
    @ObservedObject var missions: MissionControl
    @ObservedObject var debrief: DebriefModel
    let slack: SlackModel
    let onSlackDock: () -> Void

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 8) {
            Text(CommsSidePanelChrome.awayTeamsLine(teams: missions.missions.count,
                                                    debriefsOpen: debrief.openID == nil ? 0 : 1))
                .font(lfont(16)).tracking(0.8).foregroundColor(t("text")).lineLimit(1)
            SlackReadout(theme: t, slack: slack, onOpen: onSlackDock)
        }
    }
}

/// Slack's unread, activity and to-do counts from the probe page. The SIGN IN pill (only while the page
/// is a sign-in wall) opens the dock on the sign-in page; the SLACK QUICK pill is the way in otherwise.
private struct SlackReadout: View {
    let theme: Theme
    @ObservedObject var slack: SlackModel
    let onOpen: () -> Void

    var body: some View {
        let t = theme
        let lines = CommsSidePanelChrome.slackReadoutLines(
            enabled: slack.enabled, needsSignIn: slack.needsSignIn, unread: slack.unread,
            mentions: slack.mentions, activity: slack.activity, todos: slack.todos,
            topChannel: slack.topChannel, topChannelCount: slack.topChannelCount)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(lines[0]).font(lfont(13)).tracking(0.8).foregroundColor(t("info")).lineLimit(1)
                if slack.enabled, slack.needsSignIn {
                    LPill(theme: t, label: "SIGN IN", role: "pillNow", height: 20) { onOpen() }
                }
                Spacer(minLength: 0)
            }
            Text(lines[1]).font(lfont(13)).tracking(0.8).foregroundColor(t("numeral")).lineLimit(1)
        }
    }
}
