import CoreGraphics
import SwiftUI

/// One closed LCARS mini-elbow: a 14 pt spine down the left, a 20 pt top bar, 18 pt outer corner,
/// 12 pt concave inner fillet, and 10 pt rounded bottom-left spine corner.
struct MiniElbowShape: Shape {
    let width: CGFloat
    var spine = DaxHoverCardMetrics.spine
    var bar = DaxHoverCardMetrics.bar
    var outer = DaxHoverCardMetrics.outerRadius
    var inner = DaxHoverCardMetrics.innerRadius
    var bottomCorner = DaxHoverCardMetrics.bottomSpineCorner

    func path(in rect: CGRect) -> Path {
        Path(DaxMiniElbowPath.cgPath(width: min(width, rect.width), height: rect.height,
                                     spine: spine, bar: bar, outer: outer, inner: inner,
                                     bottomCorner: bottomCorner))
    }
}

/// The 4 pt footer rule: half-round tone caps 2 apart from a pillAllDay middle, like `LRule` in miniature.
struct MiniRule: View {
    let theme: Theme
    let toneHex: String

    var body: some View {
        HStack(spacing: 2) {
            Capsule(style: .continuous).fill(Color(hex: toneHex)).frame(width: 10, height: 4)
            Rectangle().fill(theme("pillAllDay")).frame(maxWidth: .infinity, maxHeight: .infinity)
            Capsule(style: .continuous).fill(Color(hex: toneHex)).frame(width: 10, height: 4)
        }
        .frame(height: 4)
    }
}

/// Style A · Mini-Elbow: the full readout card shown over rows that still overflow after auto-widening.
struct DaxPanelHoverCardView: View {
    let theme: Theme
    let item: DaxHoverItem
    var maxWidth: CGFloat = DaxHoverCardMetrics.maxWidth

    var body: some View {
        let M = DaxHoverCardMetrics.self
        let layout = DaxPanelTextMeasure.hoverLayout(for: item, maxWidth: maxWidth)
        let toneHex = daxPanelHex(item.tone, theme)
        let pillAllDayHex = theme.hexValue("pillAllDay")
        let outline = theme.outline
        let elbow = MiniElbowShape(width: layout.elbowWidth)
        let readoutShape = LSegmentShape(first: false, last: true, radius: M.bar / 2)
        let cardOutline = UnevenRoundedRectangle(topLeadingRadius: M.outerRadius,
                                                 bottomLeadingRadius: M.bottomSpineCorner,
                                                 bottomTrailingRadius: M.bodyCorner,
                                                 topTrailingRadius: M.bar / 2)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: M.elbowBarGap) {
                Text(item.elbowLabel.uppercased())
                    .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                    .foregroundColor(outline ? Color(hex: toneHex) : theme.r2Ink(onHex: toneHex))
                    .padding(.leading, M.elbowLeadingPadding)
                    .padding(.trailing, M.elbowTrailingPadding)
                    .frame(width: layout.elbowWidth, height: M.bar, alignment: .trailing)
                Text(item.readout.uppercased())
                    .font(lfont(12, 700)).tracking(0.78).lineLimit(1)
                    .foregroundColor(outline ? Color(hex: toneHex) : theme.r2Ink(onHex: pillAllDayHex))
                    .padding(.horizontal, M.readoutHorizontalPadding)
                    .frame(maxWidth: .infinity, minHeight: M.bar, maxHeight: M.bar, alignment: .trailing)
                    .background {
                        if outline {
                            readoutShape.strokeBorder(Color(hex: toneHex), lineWidth: 2)
                        } else {
                            readoutShape.fill(Color(hex: pillAllDayHex))
                        }
                    }
            }
            .frame(height: M.bar)
            VStack(alignment: .leading, spacing: M.footerTop) {
                Text(item.text)
                    .font(lfont(15)).foregroundColor(theme("numeral"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(Halo())
                MiniRule(theme: theme, toneHex: toneHex)
            }
            .padding(.leading, M.spine + M.bodyLeading)
            .padding(.trailing, M.bodyTrailing)
            .padding(.top, M.bodyTop)
            .padding(.bottom, M.footerBottom)
        }
        .frame(width: layout.size.width, alignment: .topLeading)
        .background(alignment: .topLeading) {
            Group {
                if outline {
                    elbow.stroke(Color(hex: toneHex), lineWidth: 2)
                } else {
                    elbow.fill(Color(hex: toneHex))
                }
            }
            .frame(width: layout.elbowWidth)
        }
        .background {
            cardOutline
                .fill(Color(hex: "#090D16").opacity(outline ? 0.94 : 0.92))
                .overlay {
                    if !outline {
                        cardOutline.stroke(Color.white.opacity(0.10), lineWidth: 1)
                    }
                }
        }
        .compositingGroup()
        .modifier(Raised())
    }
}
