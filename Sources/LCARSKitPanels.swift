import SwiftUI

// The kit's small pieces: rail panels, indicator lights, rules and the data cascade.

/// Which side a rail panel's text hugs: trailing on the column's left rail, leading on a right rail.
enum LRailAlignment {
    case leading, trailing
}

/// A rail panel: the small code at the top, the label at the bottom, both on the side the rail faces.
struct LRailPanel: View {
    let theme: Theme
    var code: String? = nil
    let label: String
    var role = "railCore"
    /// A fill color that overrides `role`, so a rail panel can match its section's rail exactly.
    var fillHex: String? = nil
    var alignment: LRailAlignment = .trailing
    var minHeight: CGFloat = 44
    var codeSize: CGFloat = 10
    /// Filled even in the outline theme, for a selected tab that must read as lit.
    var solid = false
    /// The panel's outline: a plain rectangle, or a frame's elbow-rounded shape.
    var shape: AnyShape = AnyShape(Rectangle())
    /// False when an LElbowView behind it already draws the fill, so the outline theme strokes it once.
    var filled = true

    private var fill: String { fillHex ?? theme.hexValue(role) }
    private var leading: Bool { alignment == .leading }

    var body: some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: 4) {
            if let code {
                Text(code.uppercased())
                    .font(lfont(codeSize, 600)).tracking(0.8).lineLimit(1)
            }
            Spacer(minLength: 2)
            Text(label.uppercased())
                .font(lfont(13, 700)).tracking(0.78).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity,
               alignment: leading ? .topLeading : .topTrailing)
        .modifier(LRailPanelFill(theme: theme, hex: fill, lit: solid || !theme.outline, shape: shape, filled: filled))
    }
}

/// A rail panel's fill, or only its ink when the frame's elbow behind it is the fill.
private struct LRailPanelFill: ViewModifier {
    let theme: Theme
    let hex: String
    let lit: Bool
    let shape: AnyShape
    let filled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if filled {
            content.lcarsFill(theme, hex, lit: lit, shape)
        } else {
            content.foregroundColor(lit ? theme.r2Ink(onHex: hex) : Color(hex: hex))
        }
    }
}

/// A frame's rail, its elbows and their arms, as LCARSElbow's one path in one color: filled, or
/// stroked once in the outline theme.
struct LElbowShape: Shape {
    let rail: CGFloat
    let top: LCARSElbow.End
    let bottom: LCARSElbow.End

    func path(in r: CGRect) -> Path {
        Path(LCARSElbow.railPath(rail: rail, height: r.height, top: top, bottom: bottom))
            .offsetBy(dx: r.minX, dy: r.minY)
    }
}

struct LElbowView: View {
    let theme: Theme
    let hex: String
    let rail: CGFloat
    var top: LCARSElbow.End = .square
    var bottom: LCARSElbow.End = .square
    /// For a right rail: the rail on the right, the arm reaching left. Give it a frame
    /// `LCARSElbow.armEnd(rail:)` wide at the frame's trailing edge.
    var mirrored = false

    var body: some View {
        let shape = LElbowShape(rail: rail, top: top, bottom: bottom)
        Group {
            if theme.outline {
                shape.stroke(Color(hex: hex), lineWidth: 2)
            } else {
                shape.fill(Color(hex: hex))
            }
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }
}

/// How an indicator's unlit square is drawn: an outline, or a solid dim block in dense rows.
enum LIndicatorStyle {
    case outline, solid
}

/// A square indicator light, replacing checkboxes and pin icons: warn amber when lit, railCore outlined
/// (or pillAllDay solid) when not.
struct LIndicator: View {
    let theme: Theme
    var lit = false
    var size: CGFloat = 12
    var style: LIndicatorStyle = .outline

    var body: some View {
        Group {
            if lit {
                Rectangle().fill(theme("warn"))
            } else if style == .solid {
                Rectangle().fill(theme("pillAllDay"))
            } else {
                Rectangle().strokeBorder(theme("railCore"), lineWidth: 2)
            }
        }
        .frame(width: size, height: size)
    }
}

/// An 8-pt rule: a short rounded cap at each end, 4 apart from a pillAllDay middle.
struct LRule: View {
    let theme: Theme

    var body: some View {
        HStack(spacing: 4) {
            cap
            Rectangle().fill(theme("pillAllDay")).frame(maxWidth: .infinity, maxHeight: .infinity)
            cap
        }
        .frame(height: 8)
    }

    private var cap: some View {
        Capsule(style: .continuous).fill(theme("cap")).frame(width: 12, height: 8)
    }
}

/// The data cascade: 11-pt rows, wide tracking, alternating accent and numeral colors.
struct LCascade: View {
    let theme: Theme
    let rows: [String]
    var spacing: CGFloat = 2
    var alignment: Alignment = .leading
    /// A fixed width per character, so equal-length rows line up at both edges like a readout.
    var cellWidth: CGFloat? = nil
    /// Each row's color role, by index, repeating: accent and numeral by default.
    var roles: [String] = ["accent", "numeral"]

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                line(row.uppercased())
                    .font(lfont(11, 600).monospacedDigit()).lineLimit(1)
                    .foregroundColor(theme(roles.isEmpty ? "numeral" : roles[i % roles.count]))
                    .frame(maxWidth: .infinity, alignment: alignment)
            }
        }
    }

    @ViewBuilder
    private func line(_ row: String) -> some View {
        if let cellWidth {
            HStack(spacing: 0) {
                ForEach(Array(row.enumerated()), id: \.offset) { _, c in
                    Text(String(c)).frame(width: cellWidth)
                }
            }
        } else {
            Text(row).tracking(1.54)
        }
    }
}
