import SwiftUI

// A flyout's rail in the R2 style: the top elbow, the rail panels and the bottom elbow. Each elbow is one
// LCARSElbow path in one color, and it takes the panel that touches it into the same path.

/// A panel on a flyout's rail: a small code at the top and the label at the bottom, in its own color.
struct TodoRailPanel {
    var code: String? = nil
    let label: String
    let hex: String
    var slot = TodoRailSlot()
}

struct TodoRailColumn: View {
    let theme: Theme
    let panels: [TodoRailPanel]
    /// The rail on the right, its arms reaching left.
    var mirrored = false

    private let rail = LCARSSpec.railFlyout
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: rail) }

    var body: some View {
        GeometryReader { g in
            let heights = TodoRailStack.heights(total: g.size.height, slots: panels.map(\.slot))
            let tops = starts(heights)
            ZStack(alignment: .topLeading) {
                ForEach(Array(panels.enumerated()), id: \.offset) { i, panel in
                    piece(i, heights: heights, tops: tops, panel: panel)
                }
                ForEach(Array(panels.enumerated()), id: \.offset) { i, panel in
                    label(panel)
                        .frame(width: rail, height: max(0, heights[i]))
                        .offset(x: mirrored ? armEnd - rail : 0, y: tops[i])
                }
            }
            .frame(width: armEnd, height: g.size.height, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)
        }
    }

    /// Where each panel's label area starts: under the top elbow, then 5 apart.
    private func starts(_ heights: [CGFloat]) -> [CGFloat] {
        var y = LCARSElbow.height
        return heights.map { h in
            defer { y += h + LCARSSpec.panelGap }
            return y
        }
    }

    /// The first panel and the top elbow are one path, as are the last panel and the bottom elbow.
    @ViewBuilder
    private func piece(_ i: Int, heights: [CGFloat], tops: [CGFloat], panel: TodoRailPanel) -> some View {
        let first = i == 0
        let last = i == panels.count - 1
        let top = first ? 0 : tops[i]
        let height = heights[i] + (first ? LCARSElbow.height : 0) + (last ? LCARSElbow.height : 0)
        if first || last {
            LElbowView(theme: theme, hex: panel.hex, rail: rail,
                       top: first ? .elbow : .square, bottom: last ? .elbow : .square, mirrored: mirrored)
                .frame(width: armEnd, height: max(0, height))
                .offset(y: top)
        } else {
            Color.clear
                .lcarsFill(theme, panel.hex, lit: !theme.outline, Rectangle())
                .frame(width: rail, height: max(0, height))
                .offset(x: mirrored ? armEnd - rail : 0, y: top)
        }
    }

    private func label(_ panel: TodoRailPanel) -> some View {
        VStack(alignment: mirrored ? .leading : .trailing, spacing: 2) {
            if let code = panel.code {
                Text(code.uppercased()).font(lfont(10, 600)).tracking(0.8).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(panel.label.uppercased()).font(lfont(12, 700)).tracking(0.7).lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 5).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mirrored ? .topLeading : .topTrailing)
        .foregroundColor(theme.outline ? Color(hex: panel.hex) : theme.r2Ink(onHex: panel.hex))
        .clipped()
    }
}
