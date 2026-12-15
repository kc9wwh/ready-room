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
