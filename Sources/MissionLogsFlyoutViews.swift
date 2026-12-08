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
        return "\(state.filtered.count) OF \(state.logs.count) LOGS"
    }
}

// MARK: - List

struct MissionLogList: View {
    let theme: Theme
    @ObservedObject var state: MissionLogsFlyoutState

    var body: some View {
        let t = theme
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                TextField("SEARCH LOGS…", text: $state.query)
                    .textFieldStyle(.plain)
                    .font(lfont(15))
                    .foregroundColor(t("accent"))
                    .padding(.bottom, 2)
                    .overlay(alignment: .bottom) { Rectangle().fill(t("lineDim")).frame(height: 2) }
                if !state.query.isEmpty {
                    TodoPill(theme: t, label: "CLEAR") { state.query = "" }
                }
                TodoPill(theme: t, label: "↻", hex: t.hexValue("pillNext"), on: true) { state.reload() }
                    .help("Scan the missions folder again")
            }
            Rectangle().fill(t("lineDim")).frame(height: 2)
            if state.logs.isEmpty {
                empty("NO MISSION LOGS", note: "Debriefs appear here once away teams write them.")
            } else if state.filtered.isEmpty {
                empty("NO MATCHES", note: "Nothing matches “\(state.query)”.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(state.filtered) { log in row(log, t) }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private func row(_ log: MissionLog, _ t: Theme) -> some View {
        Button { state.select(log.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    logBadge(log.missionNumber.isEmpty ? "LOG" : log.missionNumber, t, t.hexValue("pillNext"))
                    Text(log.commander.isEmpty ? "AWAY TEAM" : log.commander.uppercased())
                        .font(lfont(11)).tracking(0.6).foregroundColor(t("labelHi")).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(log.stardate.isEmpty ? "NO STARDATE" : log.stardate)
                        .font(lfont(11)).tracking(0.6).foregroundColor(t("dim")).fixedSize()
                }
                Text(log.title.uppercased())
                    .font(lfont(14, 600)).tracking(0.4).foregroundColor(t("text"))
                    .lineLimit(1).truncationMode(.tail)
                if !log.summary.isEmpty {
                    Text(log.summary)
                        .font(lfont(12)).foregroundColor(t("dim"))
                        .lineLimit(2).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(t("lineDim").opacity(0.3)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }

    private func empty(_ title: String, note: String) -> some View {
        let t = theme
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(lfont(17, 600)).tracking(1.4).foregroundColor(t("labelHi"))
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
            HStack(spacing: 5) {
                TodoPill(theme: t, label: "◂ LOGS", hex: t.hexValue("pillNext"), on: true) { back() }
                    .help("Back to the list (Esc)")
                TodoPill(theme: t, label: "FINDER ↗", hex: t.hexValue("pill"), on: true) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: log.path)])
                }
                .help(log.fileName)
                Spacer(minLength: 0)
            }
            metadata(t)
            Rectangle().fill(t("lineDim")).frame(height: 2)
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
                logBadge(log.missionNumber.isEmpty ? "LOG" : log.missionNumber, t, t.hexValue("pillNext"))
                logBadge(log.stardate.isEmpty ? "NO STARDATE" : "SD \(log.stardate)", t, t.hexValue("railAtmos"))
                Text(log.commander.isEmpty ? "AWAY TEAM" : log.commander.uppercased())
                    .font(lfont(12, 600)).tracking(0.8).foregroundColor(t("labelHi")).lineLimit(1)
                Spacer(minLength: 0)
            }
            if !log.summary.isEmpty {
                Text(log.summary)
                    .font(lfont(13)).foregroundColor(t("dim"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A small rounded LCARS status badge.
func logBadge(_ text: String, _ t: Theme, _ hex: String) -> some View {
    Text(text)
        .font(lfont(11, 600)).tracking(0.7).lineLimit(1)
        .padding(.horizontal, 7).frame(height: 18)
        .surface(t, hex, RoundedRectangle(cornerRadius: 9))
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
                .font(lfont(level <= 2 ? 18 : 15, 600)).tracking(level <= 2 ? 1.2 : 0.8)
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
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(theme("info"))
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(theme("lineDim").opacity(0.35)))
                .fixedSize(horizontal: false, vertical: true)
        case .rule:
            Rectangle().fill(theme("lineDim")).frame(height: 2)
        case .table(let headers, let rows):
            table(headers, rows)
        case .paragraph(let text):
            rich(text).font(lfont(13)).foregroundColor(theme("text"))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A bordered grid: an accent header row and alternating body rows, each column sharing the width evenly.
    private func table(_ headers: [String], _ rows: [[String]]) -> some View {
        VStack(spacing: 0) {
            tableRow(headers, header: true)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                Rectangle().fill(theme("lineDim")).frame(height: 1)
                tableRow(cells, header: false)
                    .background(index.isMultiple(of: 2) ? Color.clear : theme("lineDim").opacity(0.12))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme("lineDim"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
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
        .padding(.vertical, 5).padding(.horizontal, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(header ? theme("lineDim").opacity(0.35) : Color.clear)
    }

    /// Markdown's inline styling where it reads, plain text where it doesn't.
    private func rich(_ s: String) -> Text {
        if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(a)
        }
        return Text(s)
    }
}
