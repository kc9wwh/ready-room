import SwiftUI

// The side panel's MISSIONS section, one row per conversation with the newest at the bottom, and
// its SYS section, which closes the panel with the bottom elbow and the stardate bar.

/// Each status's theme role, from the spec's MISSIONS table.
func missionHex(_ status: MissionStatus, _ t: Theme) -> String {
    switch status {
    case .active: return t.hexValue("pillNext")
    case .waiting, .denied: return t.hexValue("warn")
    case .done, .ended: return t.hexValue("dim")
    case .fault: return t.hexValue("alert")
    }
}

struct CommsMissionsSection: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let rail: CGFloat

    private static let codeWidth: CGFloat = 54
    private static let gap: CGFloat = 8

    var body: some View {
        let t = theme
        let counts = MissionCounts(comms.missions.map(\.status))
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railCore"), code: "MISSIONS") {
            VStack(alignment: .leading, spacing: 6) {
                Text(counts.label)
                    .font(lfont(12, 600)).tracking(1).foregroundColor(t("labelHi")).lineLimit(1)
                NewestRowsLayout(spacing: 4) {
                    ForEach(comms.missions) { row($0, open: $0.id == comms.openMission, t) }
                }
            }
        }
    }

    /// The status of its latest step, what he asked first on one line, APPROVE and DENY while it waits, and a
    /// sweep while it runs. The open mission's title stays bright between steps.
    private func row(_ e: CommsMission, open: Bool, _ t: Theme) -> some View {
        let code = UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, bottomTrailingRadius: 4, topTrailingRadius: 4)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Self.gap) {
                Text(e.status.code)
                    .font(lfont(12, 600)).tracking(1).lineLimit(1)
                    .frame(width: Self.codeWidth, height: 20)
                    .surface(t, missionHex(e.status, t), code, solid: true)
                Text(e.title)
                    .font(lfont(15)).foregroundColor(titleColor(e.status, open: open, t)).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if e.status == .waiting {
                    TodoPill(theme: t, label: "APPROVE", hex: t.hexValue("warn"), on: true) { comms.approve() }.fixedSize()
                    TodoPill(theme: t, label: "DENY", hex: t.hexValue("pill"), on: true) { comms.deny() }.fixedSize()
                }
            }
            if e.status == .active {
                WorkingSweep(color: t("info"), off: t("dim").opacity(0.28), segments: 12)
                    .frame(width: 96)
                    .padding(.leading, Self.codeWidth + Self.gap)
            }
        }
    }

    private func titleColor(_ status: MissionStatus, open: Bool, _ t: Theme) -> Color {
        if status == .waiting { return t("warn") }
        return status.isFinished && !open ? t("dim") : t("text")
    }
}

/// Rows top to bottom, keeping as many of the last (newest) rows as fit the height it's offered; older rows drop
/// off the top and are placed out of sight.
struct NewestRowsLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let heights = rowHeights(subviews, width: width)
        let shown = Self.fittingCount(heights, in: proposal.height ?? .infinity, spacing: spacing)
        return CGSize(width: width, height: Self.stackHeight(heights.suffix(shown), spacing: spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = rowHeights(subviews, width: bounds.width)
        let first = subviews.count - Self.fittingCount(heights, in: bounds.height, spacing: spacing)
        var y = bounds.minY
        for (i, row) in subviews.enumerated() {
            guard i >= first else {
                row.place(at: CGPoint(x: bounds.minX, y: bounds.minY - 10_000), proposal: .zero)
                continue
            }
            row.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: heights[i]))
            y += heights[i] + spacing
        }
    }

    private func rowHeights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    /// How many rows, counted from the last, fit in `height`.
    static func fittingCount(_ heights: [CGFloat], in height: CGFloat, spacing: CGFloat) -> Int {
        var count = 0
        while count < heights.count, stackHeight(heights.suffix(count + 1), spacing: spacing) <= height + 0.5 { count += 1 }
        return count
    }

    static func stackHeight(_ heights: ArraySlice<CGFloat>, spacing: CGFloat) -> CGFloat {
        heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))
    }
}

/// mlx-audio online or offline, closing the panel with the bottom elbow and the stardate bar.
struct CommsSysSection: View {
    let theme: Theme
    @ObservedObject var comms: CommsModel
    let stardate: String
    let rail: CGFloat

    var body: some View {
        let t = theme
        let offline = comms.standbyNote == CommsModel.offlineNote
        RSection(theme: t, railWidth: rail, railHex: t.hexValue("railAgenda"), code: "SYS", bottom: true, barText: stardate) {
            Text(offline ? "MLX-AUDIO OFFLINE · voicemode service start mlx-audio" : "MLX-AUDIO ONLINE")
                .font(lfont(13)).tracking(1).foregroundColor(t(offline ? "warn" : "dim"))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
