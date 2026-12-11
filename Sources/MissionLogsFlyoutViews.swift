import AppKit
import SwiftUI

// The MISSION LOGS pop-out's drawing: a compact LCARS frame with a searchable list of past debriefs and an
// in-place reader for one. It opens leftward from COMMS, so its connector arm leaves the right edge.

struct MissionLogsFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: MissionLogsFlyoutState
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            ZStack(alignment: .topLeading) {
                Color.clear
                if state.drawn {
                    let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: (g.size.width - r.maxX) / s)
                    MissionLogsPane(model: model, state: state, arm: arm)
                        .flyoutScaled(size: r.size, scale: s)
                        .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s,
                                             armOnLeft: false, armLength: arm.length * s))
                }
            }
            .animation(.easeOut(duration: FlyoutWindow.growDuration), value: state.drawn)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

struct MissionLogsPane: View {
    @ObservedObject var model: Model
    @ObservedObject var state: MissionLogsFlyoutState
    var arm: TodoArm? = nil

    var body: some View {
        let t = model.theme
        TodoPanelFrame(theme: t, cfg: model.cfg, title: "MISSION LOGS", footer: footer, arm: arm,
                       armTrailing: true, railTrailing: true, contentShown: state.phase == .open,
                       railOverride: t.hexValue("railAtmos"), close: { state.close() }) {
            if let log = state.selected {
                MissionLogReader(theme: t, log: log, back: { state.back() })
            } else {
                MissionLogList(theme: t, state: state)
            }
        }
    }

    private var footer: String {
        if let log = state.selected {
            let number = log.missionNumber.isEmpty ? "LOG" : log.missionNumber
            return "\(number) · STARDATE \(log.stardate.isEmpty ? "UNKNOWN" : log.stardate)"
        }
        return CommsSidePanelChrome.missionLogsFooter(total: state.logs.count, shown: state.filtered.count)
    }
}

// MARK: - List

struct MissionLogList: View {
    let theme: Theme
    @ObservedObject var state: MissionLogsFlyoutState

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                LField(theme: t, label: "SEARCH", text: $state.query, focused: state.searching,
                       onFocus: { state.searching = $0 })
                    .frame(height: 22)
                LGroup(theme: t, items: searchButtons, height: 22)
                    .fixedSize()
                    .help("CLEAR empties the search; ↻ scans the missions folder again")
            }
            LRule(theme: t)
            if state.logs.isEmpty {
                empty("NO MISSION LOGS", note: "Debriefs appear here once away teams write them.")
            } else if state.filtered.isEmpty {
                empty("NO MATCHES", note: "Nothing matches “\(state.query)”.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    // Rows split by rules, not boxed.
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(state.filtered.enumerated()), id: \.element.id) { i, log in
                            if i > 0 { LRule(theme: t) }
                            row(log, t)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private var searchButtons: [LGroupItem] {
        var items: [LGroupItem] = []
        if !state.query.isEmpty {
            items.append(LGroupItem("CLEAR", role: "pill", alwaysLit: true) { state.query = "" })
        }
        items.append(LGroupItem("↻", role: "pillNext", alwaysLit: true, width: 30, font: .system(size: 13, weight: .bold)) {
            state.reload()
        })
        return items
    }

    private func row(_ log: MissionLog, _ t: Theme) -> some View {
        Button { state.select(log.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    logBadge(log.missionNumber.isEmpty ? "LOG" : log.missionNumber, t, "pillNext")
                    Text(log.title.uppercased())
                        .font(lfont(14)).tracking(0.7).foregroundColor(t("text"))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(log.stardate.isEmpty ? "NO STARDATE" : log.stardate)
                        .font(lfont(12)).tracking(0.8).foregroundColor(t("labelHi")).fixedSize()
                }
                Group {
                    Text(log.commander.isEmpty ? "AWAY TEAM" : log.commander.uppercased())
                        .font(lfont(12)).tracking(0.96).foregroundColor(t("labelHi")).lineLimit(1)
                    if !log.summary.isEmpty {
                        Text(log.summary)
                            .font(lfont(13)).foregroundColor(t("labelHi"))
                            .lineLimit(2).truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, MissionCard.codeWidth + MissionCard.gap)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }

    private func empty(_ title: String, note: String) -> some View {
        let t = theme
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(lfont(17)).tracking(1.4).foregroundColor(t("labelHi"))
            Text(note).font(lfont(12)).tracking(0.5).foregroundColor(t("dim"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }
}

// MARK: - Reader

struct MissionLogReader: View {
    let theme: Theme
    let log: MissionLog
    let back: () -> Void

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 0) {
                LGroup(theme: t, items: [
                    LGroupItem("◂ LOGS", role: "pillNext", alwaysLit: true) { back() },
                    LGroupItem("FINDER", role: "pill", alwaysLit: true) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: log.path)])
                    },
                    LGroupItem("COPY MD", role: "pillNext", enabled: !log.markdownForPaste.isEmpty,
                               alwaysLit: true) { copyMarkdown() },
                ], height: 22)
                .fixedSize()
                .help("◂ LOGS goes back to the list (Esc); FINDER shows \(log.fileName); COPY MD puts the debrief's markdown on the clipboard")
                Spacer(minLength: 0)
            }
            metadata(t)
            LRule(theme: t)
            ScrollView(.vertical, showsIndicators: false) {
                MissionLogBody(theme: t, text: log.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 4)
            }
        }
    }

    private func metadata(_ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                logBadge(log.missionNumber.isEmpty ? "LOG" : log.missionNumber, t, "pillNext")
                logBadge(log.stardate.isEmpty ? "NO STARDATE" : "SD \(log.stardate)", t, "railAtmos")
                Text(log.commander.isEmpty ? "AWAY TEAM" : log.commander.uppercased())
                    .font(lfont(12, 600)).tracking(0.8).foregroundColor(t("labelHi")).lineLimit(1)
                Spacer(minLength: 0)
            }
            if !log.summary.isEmpty {
                Text(log.summary)
                    .font(lfont(13)).foregroundColor(t("labelHi"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The body draws styled text, so selecting and copying it yields the rendering. COPY MD hands over the
    /// debrief's markdown itself, for editors that paste markdown as formatted text.
    private func copyMarkdown() {
        let text = log.markdownForPaste
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// A small LCARS status badge.
func logBadge(_ text: String, _ t: Theme, _ role: String) -> some View {
    LPill(theme: t, label: text, role: role, height: 20)
        .fixedSize()
}

// MARK: - Markdown body

struct MissionLogBody: View {
    let theme: Theme
    let text: String

    var body: some View {
        let blocks = MissionMarkdown.blocks(text)
        VStack(alignment: .leading, spacing: 6) {
            if blocks.isEmpty {
                Text("(This debrief is empty.)").font(lfont(13)).italic().foregroundColor(theme("dim"))
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
    }

    @ViewBuilder
    private func view(_ block: MissionMarkdown.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text.uppercased())
                .font(lfont(level <= 2 ? 18 : 15)).tracking(level <= 2 ? 1.2 : 0.8)
                .foregroundColor(theme(level <= 2 ? "accent" : "info"))
                .padding(.top, 3)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let text, let depth):
            HStack(alignment: .top, spacing: 6) {
                Text("▸").font(lfont(12, 600)).foregroundColor(theme("accent"))
                rich(text).font(lfont(13)).foregroundColor(theme("text"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 12)
        case .quote(let text):
            HStack(alignment: .top, spacing: 6) {
                Rectangle().fill(theme("lineDim")).frame(width: 2)
                rich(text).font(lfont(13)).italic().foregroundColor(theme("dim"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let text):
            // A dark inset with a railCore underline, like a field: no rounded box.
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(theme("info"))
                .padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) {
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(Color.black.opacity(0.5))
                        Rectangle().fill(theme("railCore")).frame(height: 3)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
        case .rule:
            LRule(theme: theme)
        case .table(let headers, let rows):
            table(headers, rows)
        case .paragraph(let text):
            rich(text).font(lfont(13)).foregroundColor(theme("text"))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A flat grid: an accent header row over a 2-pt rule, then body rows split by 1-pt rules, each column
    /// sharing the width evenly. No border, no rounded corners.
    private func table(_ headers: [String], _ rows: [[String]]) -> some View {
        VStack(spacing: 0) {
            tableRow(headers, header: true)
            Rectangle().fill(theme("railCore")).frame(height: 2)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                if index > 0 { Rectangle().fill(theme("lineDim")).frame(height: 1) }
                tableRow(cells, header: false)
            }
            Rectangle().fill(theme("lineDim")).frame(height: 1)
        }
        .padding(.vertical, 2)
    }

    private func tableRow(_ cells: [String], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                rich(cell)
                    .font(header ? lfont(12, 600) : lfont(13))
                    .tracking(header ? 0.6 : 0)
                    .foregroundColor(header ? theme("accent") : theme("text"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 5).padding(.horizontal, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Markdown's inline styling where it reads, plain text where it doesn't.
    private func rich(_ s: String) -> Text {
        if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(a)
        }
        return Text(s)
    }
}
