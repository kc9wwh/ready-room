import SwiftUI

// LSection mirrored for the right edge of the screen (the COMMS side panel, its ops sub-panel and the debrief):
// the rail runs down the right, and an elbow is LCARSElbow's one path, mirrored, in the rail's color. A bar runs
// leftward from the elbow's arm: its first segment sits flush at the arm in the elbow's color, then the rest
// 8 apart, then the end cap or the bar's buttons at the far left. The rules are in docs/design/lcars-r2.md.

/// A button at the left end of an RSection's bar. The first is the bar's end cap word (HIDE, CLOSE);
/// the ones after it are square bar segments in `role`.
struct RSectionCap {
    let label: String
    var role = "pillNext"
    let action: () -> Void
}

struct RSection<Content: View>: View {
    let theme: Theme
    let railWidth: CGFloat
    let railHex: String
    /// The rail panel's label, at its bottom-left.
    let code: String
    /// The small code at the rail panel's top-left ("09-0005").
    var railCode: String? = nil
    /// Opens the frame: an elbow at the top, its bar above the content.
    var top = false
    /// Closes the frame: an elbow at the bottom, its bar below the content.
    var bottom = false
    /// A one-segment bar's text, when `segments` is empty.
    var barText = ""
    /// The bar's segments from the elbow outward; the first takes the elbow's color.
    var segments: [LBarSegment] = []
    /// The bottom bar's segments when a section has both bars; `segments` when empty.
    var bottomSegments: [LBarSegment] = []
    /// The first bar's buttons, at its left end.
    var barCaps: [RSectionCap] = []
    /// A frame's outer end with no bar: a small round corner instead of a square one.
    var cornerTop = false
    var cornerBottom = false
    @ViewBuilder let content: Content

    private var bar: CGFloat { LCARSSpec.bar }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if top { barRow(segments, caps: barCaps) }
                bodyContent
                if bottom { barRow(bottomSegments.isEmpty ? segments : bottomSegments, caps: top ? [] : barCaps) }
            }
            railPanel.frame(width: railWidth)
        }
        .background(alignment: .topTrailing) {
            LElbowView(theme: theme, hex: railHex, rail: railWidth, top: topEnd, bottom: bottomEnd, mirrored: true)
                .frame(width: LCARSElbow.armEnd(rail: railWidth))
        }
        .frame(minHeight: CommsSidePanelChrome.sectionMinHeight(topElbow: top, bottomElbow: bottom))
    }

    private var topEnd: LCARSElbow.End {
        top ? .elbow : cornerTop ? .corner(LCARSElbow.panelCorner) : .square
    }

    private var bottomEnd: LCARSElbow.End {
        bottom ? .elbow : cornerBottom ? .corner(LCARSElbow.panelCorner) : .square
    }

    /// Code top-left, label bottom-left, clear of the bars. The elbow behind draws the fill.
    private var railPanel: some View {
        LRailPanel(theme: theme, code: railCode, label: code, fillHex: railHex, alignment: .leading,
                   minHeight: 30, filled: false)
            .padding(.top, top ? bar : 0)
            .padding(.bottom, bottom ? bar : 0)
    }

    private var bodyContent: some View {
        content
            .padding(.top, top ? 10 : 6)
            .padding(.bottom, bottom ? 10 : 6)
            .padding(.leading, 8)
            .padding(.trailing, LCARSSpec.contentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(Halo())
    }

    private func shown(_ segments: [LBarSegment]) -> [LBarSegment] {
        let logical = segments.isEmpty ? [LBarSegment(barText, role: "railCore")] : segments
        return CommsSidePanelChrome.rightRailBar(logical, elbowHex: railHex)
    }

    /// The buttons (or a plain end cap) at the left, then the segments up to the arm's end.
    private func barRow(_ segments: [LBarSegment], caps barCaps: [RSectionCap]) -> some View {
        HStack(spacing: LCARSSpec.segmentGap) {
            ForEach(Array(barCaps.enumerated()), id: \.offset) { i, cap in
                if i == 0 {
                    LEndCap(theme: theme, word: cap.label, edge: .leading, action: cap.action)
                } else {
                    RBarButton(theme: theme, label: cap.label, role: cap.role, action: cap.action)
                }
            }
            LBarSegments(theme: theme,
                         segments: (barCaps.isEmpty ? [LBarSegment("", role: "cap", width: LCARSSpec.capMinWidth)] : [])
                            + shown(segments),
                         leadingCap: barCaps.isEmpty, trailingCap: false)
        }
        .padding(.trailing, LCARSFrameBar.leadingInset)
        .frame(height: bar)
    }
}

/// A square bar segment that is a button: POP OUT, PIN.
struct RBarButton: View {
    let theme: Theme
    let label: String
    var role = "pillNext"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label.uppercased())
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: LCARSSpec.bar)
                .lcarsFill(theme, theme.hexValue(role), Rectangle())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .fixedSize()
    }
}
