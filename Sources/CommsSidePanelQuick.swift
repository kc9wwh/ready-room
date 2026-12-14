import SwiftUI

// The QUICK section's TUI pill. Its color says where the pane stands: open, running minimized, or nothing
// running. The pane's tabs hold every shell, so QUICK needs no other
// launchers. The terminal's bridge leaves the TUI pill while its pane is open.

struct QuickAccessButtons: View {
    let theme: Theme
    var status: QuickTerminalStatus = .idle
    var tabCount = 0
    var flashing = false
    var connector: PopoutConnector? = nil
    var onQuickTerminal: () -> Void = {}
    @Environment(\.glassLayer) private var glassLayer

    static let height: CGFloat = 26

    var body: some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: [tui], height: Self.height)
                .fixedSize()
                .background(alignment: .leading) { bridge }
                .background {
                    // The terminal flyout's connector arm anchors to the TUI pill's midpoint.
                    GeometryReader { geo in
                        Color.clear.preference(key: TUIAnchorKey.self,
                                               value: glassLayer == .underlay
                                                   ? nil : geo.frame(in: .named(CommsSidePanelRoot.space)).midY)
                    }
                }
                .help(tooltip)
            Spacer(minLength: 0)
        }
    }

    private var tui: LGroupItem {
        // Typed apart: CI's compiler can't infer `48 + (cond ? 14 : 0)` as a CGFloat.
        let width: CGFloat = tabCount > 1 ? 62 : 48
        let role = flashing ? "alert" : CommsSidePanelChrome.quickRole(status)
        return LGroupItem(CommsSidePanelChrome.tuiLabel(tabs: tabCount), role: role,
                          alwaysLit: true, width: width) { onQuickTerminal() }
    }

    /// The stub of the terminal's 14-pt bridge, from the panel's left edge in under the open TUI pill.
    @ViewBuilder
    private var bridge: some View {
        if status == .open {
            if connector == .stubAndCap {
                LSegmentShape(first: true, last: false, radius: LCARSSpec.bridgeHeight / 2)
                    .fill(theme("pillNow"))
                    .frame(width: 14, height: LCARSSpec.bridgeHeight)
                    .offset(x: -4)
            } else {
                Rectangle().fill(theme("pillNow"))
                    .frame(width: 20, height: LCARSSpec.bridgeHeight)
                    .offset(x: -8)
            }
        }
    }

    private var tooltip: String {
        switch status {
        case .open: return "TUI pane open. Click TUI to minimize"
        case .minimized: return "TUI running in the background; click TUI to restore"
        case .idle: return "Open the TUI pane"
        }
    }
}
