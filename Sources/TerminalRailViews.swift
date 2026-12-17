import SwiftUI

/// The terminal's right rail below the top elbow: a panel per shell tab (01 ZSH, 02 ZSH, ...), a + that
/// opens another, and the quick panel, which takes the QUICK pill's color, runs into the bottom
/// elbow as one path and receives the bridge. Drawn `armEnd` wide at the frame's trailing edge.
struct TerminalRailPanels: View {
    let theme: Theme
    @ObservedObject var tabs: TerminalTabsModel
    let frameSize: CGSize

    private var rail: CGFloat { TerminalRailLayout.rail }
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: TerminalRailLayout.rail) }

    var body: some View {
        let items = tabs.railItems
        let tabHeight = TerminalRailLayout.tabHeight(count: tabs.tabs.count)
        let frames = TerminalRailLayout.panelFrames(heights: items.map { height($0, tab: tabHeight) })
        let quickTop = TerminalRailLayout.quickTop(after: frames)
        let quickHex = theme.hexValue(TerminalMetrics.quickRole)
        ZStack(alignment: .topLeading) {
            LElbowView(theme: theme, hex: quickHex, rail: rail, top: .square, bottom: .elbow, mirrored: true)
                .frame(width: armEnd, height: max(LCARSElbow.height, frameSize.height - quickTop))
                .offset(y: quickTop)
                .allowsHitTesting(false)
            quickLabel(hex: quickHex, top: quickTop)
            ForEach(Array(zip(items, frames)), id: \.0.code) { item, frame in
                TerminalRailButton(theme: theme, item: item, session: session(item.kind),
                                   labelled: frame.height >= TerminalRailLayout.labelledHeight,
                                   onClose: close(item.kind)) { act(item.kind) }
                    .frame(width: rail, height: frame.height)
                    .offset(x: armEnd - rail, y: frame.minY)
            }
        }
        .frame(width: armEnd, height: frameSize.height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.15), value: items)
    }

    private func height(_ item: TerminalRailItem, tab: CGFloat) -> CGFloat {
        item.kind == .add ? TerminalRailLayout.addHeight : tab
    }

    private func act(_ kind: TerminalRailItem.Kind) {
        switch kind {
        case .tab(let id): tabs.activate(id)
        case .add: tabs.openTab()
        }
    }

    private func session(_ kind: TerminalRailItem.Kind) -> TerminalSession? {
        guard case .tab(let id) = kind else { return nil }
        return tabs.tabs.first { $0.id == id }?.session
    }

    /// A tab panel's menu: close that tab.
    private func close(_ kind: TerminalRailItem.Kind) -> (() -> Void)? {
        guard case .tab(let id) = kind else { return nil }
        return { tabs.close(id) }
    }

    /// The quick panel's words: TERMINAL at the top, QUICK small above the elbow's curve.
    private func quickLabel(hex: String, top: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("TERMINAL").font(lfont(9, 700)).tracking(0.2).minimumScaleFactor(0.75)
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

/// One rail panel: the small code at the top, the label at the bottom, both on the rail's open side. A short
/// panel shows only its code. Right-click a tab to close it; its tooltip is the shell's own title.
struct TerminalRailButton: View {
    let theme: Theme
    let item: TerminalRailItem
    var session: TerminalSession? = nil
    var labelled = true
    var onClose: (() -> Void)? = nil
    let action: () -> Void

    private var lit: Bool { item.role == "accent" || !theme.outline }
    private var isAdd: Bool { if case .add = item.kind { return true } else { return false } }

    var body: some View {
        let hex = theme.hexValue(item.role)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                if !item.code.isEmpty { Text(item.code).font(lfont(10, 600)).tracking(0.8) }
                if labelled || isAdd {
                    Spacer(minLength: 2)
                    // Antonio draws "+" too small; the system face reads at rail size.
                    Text(item.label).font(isAdd ? .system(size: 17, weight: .bold) : lfont(12, 700))
                        .tracking(isAdd ? 0 : 0.6)
                }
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
        .contextMenu {
            if let onClose { Button("Close Tab", action: onClose) }
        }
    }

    private var tooltip: String {
        guard item.kind != .add else { return "New tab (⌘T)" }
        let title = session?.screen.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = title.isEmpty ? "tab \(item.code)" : title
        return "Switch to \(name). Right-click to close"
    }
}
