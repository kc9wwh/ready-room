import CoreGraphics
import Foundation

/// The R2 elbow: a frame's rail, its outer radius, its arm and its inner radius as ONE closed path in
/// one color. Never a rail rect plus a bar rect. The rules are in docs/design/lcars-r2.md.
enum LCARSElbow {
    /// How one end of a rail is drawn.
    enum End: Equatable {
        /// Square, where the rail meets the next panel.
        case square
        /// A small round corner, for a frame's outer end that has no bar (the top frame's top).
        case corner(CGFloat)
        /// The elbow: the outer radius, the arm out to `armEnd`, and the inner radius back to the rail.
        case elbow
    }

    /// The top frame's small outer corner.
    static let panelCorner: CGFloat = 16

    /// Where the arm ends and the bar's first segment starts: rail + inner corner (116 on a 72 rail).
    static func armEnd(rail: CGFloat) -> CGFloat { rail + LCARSSpec.innerCorner }

    /// The elbow's height: bar + inner corner (66).
    static var height: CGFloat { LCARSSpec.bar + LCARSSpec.innerCorner }

    /// A rail `height` tall with the given ends, as one closed path. For a 72 rail and a 66 height with
    /// a top elbow it is the spec's `M0 66 V48 A48 48 0 0 1 48 0 H116 V22 A44 44 0 0 0 72 66 Z`.
    static func railPath(rail: CGFloat, height h: CGFloat, top: End, bottom: End) -> CGPath {
        let p = CGMutablePath()
        let arm = armEnd(rail: rail)
        let bar = LCARSSpec.bar
        let inner = LCARSSpec.innerCorner
        let outer = LCARSSpec.outerElbow(rail: rail)

        p.move(to: CGPoint(x: 0, y: h / 2))
        switch top {
        case .square:
            p.addLine(to: .zero)
            p.addLine(to: CGPoint(x: rail, y: 0))
        case .corner(let r):
            p.addArc(tangent1End: .zero, tangent2End: CGPoint(x: rail, y: 0), radius: r)
            p.addLine(to: CGPoint(x: rail, y: 0))
        case .elbow:
            p.addArc(tangent1End: .zero, tangent2End: CGPoint(x: arm, y: 0), radius: outer)
            p.addLine(to: CGPoint(x: arm, y: 0))
            p.addLine(to: CGPoint(x: arm, y: bar))
            p.addArc(tangent1End: CGPoint(x: rail, y: bar), tangent2End: CGPoint(x: rail, y: h), radius: inner)
        }
        switch bottom {
        case .square:
            p.addLine(to: CGPoint(x: rail, y: h))
            p.addLine(to: CGPoint(x: 0, y: h))
        case .corner(let r):
            p.addLine(to: CGPoint(x: rail, y: h))
            p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: .zero, radius: r)
        case .elbow:
            p.addArc(tangent1End: CGPoint(x: rail, y: h - bar), tangent2End: CGPoint(x: arm, y: h - bar), radius: inner)
            p.addLine(to: CGPoint(x: arm, y: h - bar))
            p.addLine(to: CGPoint(x: arm, y: h))
            p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: .zero, radius: outer)
        }
        p.closeSubpath()
        return p
    }
}

/// One colored segment of a frame bar.
struct LBarSegment: Equatable {
    let text: String
    let role: String
    /// A fixed width; nil takes an equal share of what's left.
    var width: CGFloat? = nil
    /// A fill that overrides `role`, so the first segment can match its elbow exactly.
    var hex: String? = nil

    init(_ text: String, role: String, width: CGFloat? = nil, hex: String? = nil) {
        self.text = text
        self.role = role
        self.width = width
        self.hex = hex
    }
}

/// A frame bar's segments as they meet the elbow.
enum LCARSFrameBar {
    /// The first segment starts flush at the arm's end, so it sits this far past the rail's inner edge.
    static var leadingInset: CGFloat { LCARSSpec.innerCorner }

    /// Where the first segment starts, from the rail's outer edge: the elbow's arm end.
    static func firstSegmentX(rail: CGFloat) -> CGFloat { rail + leadingInset }

    /// The segments with the first one in the elbow's color, so the elbow, its arm and the first
    /// segment read as one piece.
    static func resolve(_ segments: [LBarSegment], elbowHex: String) -> [LBarSegment] {
        guard let first = segments.first else { return [] }
        let lead = LBarSegment(first.text, role: first.role, width: first.width, hex: elbowHex)
        return [lead] + segments.dropFirst()
    }
}
