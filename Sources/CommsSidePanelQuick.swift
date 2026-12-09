import SwiftUI

// The QUICK section's launchers: one flush group, TUI first. A pill's color says where its session stands:
// open, running minimized, or nothing running. The terminal's bridge leaves the TUI pill while its pane is open.

struct QuickAccessButtons: View {
    let theme: Theme
    var status: QuickTerminalStatus = .idle
    var tabCount = 0
    var live: Set<TerminalLauncher> = []
    var active: TerminalLauncher? = nil
    var onQuickTerminal: () -> Void = {}
    /// Starts a launcher other than the TUI. Nil leaves those launchers off until the terminal can start them.
    var onLaunch: ((CommsQuickLauncher) -> Void)? = nil
    @Environment(\.glassLayer) private var glassLayer

    static let height: CGFloat = 26

    var body: some View {
        HStack(spacing: 0) {
            LGroup(theme: theme, items: CommsQuickLauncher.allCases.map(item), height: Self.height)
                .fixedSize()
                .background(alignment: .leading) { bridge }
                .background {
                    // The terminal flyout's connector arm anchors to the group's midpoint, which is the TUI pill's.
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

    private func item(_ launcher: CommsQuickLauncher) -> LGroupItem {
        if launcher == .tui {
            // Typed apart: CI's compiler can't infer `48 + (cond ? 14 : 0)` as a CGFloat.
            let width: CGFloat = tabCount > 1 ? 62 : 48
            return LGroupItem(CommsSidePanelChrome.tuiLabel(tabs: tabCount), role: CommsSidePanelChrome.quickRole(status),
                              alwaysLit: true, width: width) { onQuickTerminal() }
        }
        let role = CommsSidePanelChrome.launcherRole(launcher, live: live, active: active, pane: status)
        return LGroupItem(launcher.label, role: role, enabled: onLaunch != nil, alwaysLit: true) { onLaunch?(launcher) }
    }

    /// The stub of the terminal's 14-pt bridge, from the panel's left edge in under the open TUI pill.
    @ViewBuilder
    private var bridge: some View {
        if status == .open {
            Rectangle().fill(theme("pillNow"))
                .frame(width: 20, height: LCARSSpec.bridgeHeight)
                .offset(x: -8)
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
