import CoreGraphics
import SwiftUI

/// One closed LCARS mini-elbow: a 14 pt spine down the left, a 20 pt top bar, 18 pt outer corner and
/// 12 pt inner curve. The single path keeps the outline theme's stroke clean.
struct MiniElbowShape: Shape {
    let width: CGFloat
    var spine = DaxHoverCardMetrics.spine
    var bar = DaxHoverCardMetrics.bar
    var outer = DaxHoverCardMetrics.outerRadius
    var inner = DaxHoverCardMetrics.innerRadius

    func path(in rect: CGRect) -> Path {
        let w = min(width, rect.width)
        let h = rect.height
        let k: CGFloat = 0.5522847498307936
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: outer))
        p.addCurve(to: CGPoint(x: outer, y: 0),
                   control1: CGPoint(x: 0, y: outer - k * outer),
                   control2: CGPoint(x: outer - k * outer, y: 0))
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: bar))
        p.addLine(to: CGPoint(x: spine + inner, y: bar))
        p.addCurve(to: CGPoint(x: spine, y: bar + inner),
                   control1: CGPoint(x: spine + inner, y: bar + k * inner),
                   control2: CGPoint(x: spine + k * inner, y: bar + inner))
        p.addLine(to: CGPoint(x: spine, y: h))
        p.closeSubpath()
        return Path(p)
    }
}

/// The 4 pt footer rule: half-round caps 2 apart from a pillAllDay middle, like `LRule` in miniature.
struct MiniRule: View {
    let theme: Theme

    var body: some View {
        HStack(spacing: 2) {
            Capsule(style: .continuous).fill(theme("cap")).frame(width: 6, height: 4)
            Rectangle().fill(theme("pillAllDay")).frame(maxWidth: .infinity, maxHeight: .infinity)
            Capsule(style: .continuous).fill(theme("cap")).frame(width: 6, height: 4)
        }
        .frame(height: 4)
    }
}

/// Style A · Mini-Elbow: the full readout card shown over rows that still overflow after auto-widening.
struct DaxPanelHoverCardView: View {
    let theme: Theme
    let item: DaxHoverItem

    var body: some View {
        let M = DaxHoverCardMetrics.self
        let layout = DaxPanelTextMeasure.hoverLayout(for: item)
        let toneHex = daxPanelHex(item.tone, theme)
        let pillAllDayHex = theme.hexValue("pillAllDay")
        let outline = theme.outline
        let elbow = MiniElbowShape(width: layout.elbowWidth)
        let bodyShape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                               bottomTrailingRadius: M.bodyCorner, topTrailingRadius: 0)
        ZStack(alignment: .topLeading) {
            bodyShape
                .fill(Color.black.opacity(outline ? 0.86 : 0.82))
                .frame(width: layout.size.width - M.spine, height: layout.size.height - M.bar)
                .offset(x: M.spine, y: M.bar)
            Group {
                if outline {
                    elbow.stroke(Color(hex: toneHex), lineWidth: 2)
                } else {
                    elbow.fill(Color(hex: toneHex))
                }
            }
            .frame(width: layout.elbowWidth, height: layout.size.height)
            Text(item.elbowLabel.uppercased())
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                .foregroundColor(outline ? Color(hex: toneHex) : theme.r2Ink(onHex: toneHex))
                .padding(.horizontal, M.elbowHorizontalPadding)
                .frame(width: layout.elbowWidth, height: M.bar, alignment: .leading)
            let readoutWidth = layout.size.width - layout.elbowWidth - M.elbowBarGap
            Text(item.readout.uppercased())
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                .foregroundColor(outline ? Color(hex: toneHex) : theme.r2Ink(onHex: pillAllDayHex))
                .padding(.horizontal, M.readoutHorizontalPadding)
                .frame(width: readoutWidth, height: M.bar, alignment: .trailing)
                .background {
                    if outline {
                        Capsule(style: .continuous).stroke(Color(hex: toneHex), lineWidth: 2)
                    } else {
                        Capsule(style: .continuous).fill(Color(hex: pillAllDayHex))
                    }
                }
                .offset(x: layout.elbowWidth + M.elbowBarGap, y: 0)
            Text(item.text)
                .font(lfont(15)).foregroundColor(theme("numeral"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: layout.textWidth, height: layout.textHeight, alignment: .topLeading)
                .modifier(Halo())
                .offset(x: M.spine + M.bodyLeading, y: M.bar + M.bodyTop)
            MiniRule(theme: theme)
                .frame(width: layout.textWidth, height: M.footerHeight)
                .offset(x: M.spine + M.bodyLeading,
                        y: layout.size.height - M.footerBottom - M.footerHeight)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .compositingGroup()
        .modifier(Raised())
    }
}
