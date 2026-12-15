import SwiftUI

/// The docked Slack pane's top bar: her module word at the left, CLOSE at the right. The page below
/// it is Slack itself, moved into the dock window by SlackModel.
struct SlackDockBar: View {
    let theme: Theme
    let onClose: () -> Void

    var body: some View {
        let t = theme
        HStack(spacing: 10) {
            Text("SLACK").font(lfont(15, 700)).tracking(0.8)
                .foregroundColor(Color(hex: t.hexValue("accent")))
            Text("FLEET WORKSPACE").font(lfont(12)).tracking(0.8)
                .foregroundColor(Color(hex: t.hexValue("cap")))
            Spacer(minLength: 0)
            LPill(theme: t, label: "CLOSE", role: "pillNow", height: 20, action: onClose)
        }
        .padding(.horizontal, 10)
        .frame(height: SlackDockMetrics.barHeight)
        .background(Color(hex: t.hexValue("pillAllDay")))
    }
}

/// The always-on strip under the TUI pane: unread count, the busiest channels, and the activity line.
/// Clicking it opens the dock; while undocked it is the glanceable Slack surface.
struct SlackStripView: View {
    @ObservedObject var model: Model
    @ObservedObject var slack: SlackModel
    let onOpen: () -> Void

    var body: some View {
        let t = model.theme
        Button(action: onOpen) {
            HStack(spacing: 0) {
                Rectangle().fill(Color(hex: t.hexValue("accent"))).frame(width: 6)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("SLACK").font(lfont(15, 700)).tracking(0.8)
                            .foregroundColor(Color(hex: t.hexValue("accent")))
                        if slack.needsSignIn {
                            LPill(theme: t, label: "SIGN IN", role: "pillNow", height: 20)
                        } else if let n = slack.unread {
                            Text(n == 0 ? "ALL CAUGHT UP" : "\(n) UNREAD")
                                .font(lfont(13, 700)).tracking(0.8)
                                .foregroundColor(Color(hex: t.hexValue("text")))
                        }
                        Spacer(minLength: 0)
                    }
                    if slack.needsSignIn {
                        row("Click to sign in", t("dim"))
                    } else {
                        ForEach(slack.rows) { r in
                            HStack(spacing: 8) {
                                Text(r.name.uppercased()).font(lfont(12)).tracking(0.6)
                                    .foregroundColor(Color(hex: t.hexValue("text"))).lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(r.count)").font(lfont(12, 700))
                                    .foregroundColor(Color(hex: t.hexValue("info")))
                            }
                        }
                        if slack.rows.isEmpty {
                            row(slack.unread == 0 ? "All caught up" : "…", t("dim"))
                        }
                        row(footer, t("dim"))
                    }
                }
                .padding(10)
            }
        }
        .buttonStyle(.plain)
        .background(Color(hex: t.hexValue("pillAllDay")))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ text: String, _ color: Color) -> some View {
        Text(text).font(lfont(12)).tracking(0.6).foregroundColor(color).lineLimit(1)
    }

    private var footer: String {
        let a = slack.activity.map { "ACTIVITY \($0)" } ?? "ACTIVITY —"
        let d = slack.todos.map { "TO-DOS \($0)" } ?? "TO-DOS —"
        return [a, d].joined(separator: " · ")
    }
}
