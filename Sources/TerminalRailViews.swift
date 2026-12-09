import SwiftUI

/// The terminal's right rail below the top elbow: a panel per live session (01 ZSH, 02 CLD, ...), a + that
/// starts the next idle launcher, and the quick panel, which takes the QUICK pill's color, runs into the bottom
/// elbow as one path and receives the bridge. Drawn `armEnd` wide at the frame's trailing edge.
struct TerminalRailPanels: View {
    let theme: Theme
    @ObservedObject var tabs: TerminalTabsModel
    let frameSize: CGSize

    private var rail: CGFloat { TerminalRailLayout.rail }
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: TerminalRailLayout.rail) }

    var body: some View {
        let items = tabs.railItems
        let frames = TerminalRailLayout.panelFrames(heights: items.map(height))
        let quickTop = TerminalRailLayout.quickTop(after: frames)
        let quickHex = theme.hexValue(TerminalMetrics.quickRole)
        ZStack(alignment: .topLeading) {
            LElbowView(theme: theme, hex: quickHex, rail: rail, top: .square, bottom: .elbow, mirrored: true)
                .frame(width: armEnd, height: max(LCARSElbow.height, frameSize.height - quickTop))
                .offset(y: quickTop)
                .allowsHitTesting(false)
            quickLabel(hex: quickHex, top: quickTop)
            ForEach(Array(zip(items, frames)), id: \.0.code) { item, frame in
                TerminalRailButton(theme: theme, item: item) { act(item.kind) }
                    .frame(width: rail, height: frame.height)
                    .offset(x: armEnd - rail, y: frame.minY)
            }
        }
        .frame(width: armEnd, height: frameSize.height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.15), value: items)
    }

    private func height(_ item: TerminalRailItem) -> CGFloat {
        if case .add = item.kind { return TerminalRailLayout.addHeight }
        return TerminalRailLayout.tabHeight
    }

    private func act(_ kind: TerminalRailItem.Kind) {
        switch kind {
        case .tab(let id): tabs.activate(id)
        case .add: tabs.launchNext()
        }
    }

    /// The quick panel's words: TUI at the top, QUICK small above the elbow's curve.
    private func quickLabel(hex: String, top: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("TUI").font(lfont(13, 700)).tracking(0.78)
            Spacer(minLength: 2)
            Text("QUICK").font(lfont(10, 600)).tracking(0.8)
        }
        .lineLimit(1)
        .foregroundColor(theme.outline ? Color(hex: hex) : theme.r2Ink(onHex: hex))
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .frame(width: rail, height: max(0, frameSize.height - LCARSElbow.height - top), alignment: .topLeading)
        .offset(x: armEnd - rail, y: top)
        .allowsHitTesting(false)
    }
}

/// One rail panel: the small code at the top, the label at the bottom, both on the rail's open side.
struct TerminalRailButton: View {
    let theme: Theme
    let item: TerminalRailItem
    let action: () -> Void

    private var lit: Bool { item.role == "accent" || !theme.outline }
    private var isAdd: Bool { if case .add = item.kind { return true } else { return false } }

    var body: some View {
        let hex = theme.hexValue(item.role)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.code).font(lfont(10, 600)).tracking(0.8)
                Spacer(minLength: 2)
                // Antonio draws "+" too small; the system face reads at rail size.
                Text(item.label).font(isAdd ? .system(size: 17, weight: .bold) : lfont(12, 700))
                    .tracking(isAdd ? 0 : 0.6)
            }
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .lcarsFill(theme, hex, lit: lit, Rectangle())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help(tooltip)
    }

    private var tooltip: String {
        switch item.kind {
        case .tab: return "Switch to \(item.label) (\(item.code))"
        case .add(let launcher): return "Start \(launcher.title.capitalized) (⌘T)"
        }
    }
}
