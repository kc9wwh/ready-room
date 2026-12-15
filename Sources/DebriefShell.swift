import SwiftUI

/// What the debrief frame says, for DebriefShell.
struct DebriefShellText {
    let missionID: String
    let topBar: String
    let bottomBar: String
    let logCode: String
}

/// The debrief display's R2 frame, drawn around the TEAM and LOG blocks once they're placed: the glass, the
/// right rail's two one-path elbows (TEAM in the state color, LOG in railAtmos), the CLOSE cap and the bars
/// that run flush into the elbows' arms, and the bridge from the mission card into the TEAM panel. The
/// elbows, bars and bridge share one shadow.
struct DebriefShell: View {
    let theme: Theme
    let cfg: AppConfig
    /// The TEAM and LOG blocks, full frame width, in the window's unscaled coordinates.
    let team: CGRect
    let log: CGRect
    let anchorY: CGFloat?
    /// The window's right edge, where the bridge meets the side panel.
    let windowRight: CGFloat
    let inset: CGFloat
    let teamHex: String
    let text: DebriefShellText
    var connectorStyle: PopoutConnector = .full(length: LCARSSpec.bridgeGap)
    let hidden: Bool
    let onClose: () -> Void

    private var logHex: String { theme.hexValue("railAtmos") }
    private var frame: CGRect { team.union(log) }
    private var elbowW: CGFloat { DebriefFrame.elbowWidth }

    var body: some View {
        ZStack(alignment: .topLeading) {
            PanelBackdrop(cfg: cfg, elbow: LCARSSpec.outerElbow(rail: DebriefFrame.rail), legacyRadius: 40,
                          railOnRight: true)
                .frame(width: frame.width + 2 * inset, height: frame.height + 2 * inset)
                .offset(x: frame.minX - inset, y: frame.minY - inset)
            Group {
                clickCatcher
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                pieces.compositingGroup().modifier(Raised())
                railLabels
            }
            .opacity(hidden ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The bridge first, so the rail covers the end that reaches into it.
    private var pieces: some View {
        ZStack(alignment: .topLeading) {
            bridge
            LElbowView(theme: theme, hex: teamHex, rail: DebriefFrame.rail, top: .elbow, bottom: .square, mirrored: true)
                .frame(width: elbowW, height: team.height)
                .offset(x: team.maxX - elbowW, y: team.minY)
            LElbowView(theme: theme, hex: logHex, rail: DebriefFrame.rail, top: .square, bottom: .elbow, mirrored: true)
                .frame(width: elbowW, height: log.height)
                .offset(x: log.maxX - elbowW, y: log.minY)
            topBar
                .frame(width: max(0, team.width - elbowW), height: LCARSSpec.bar)
                .offset(x: team.minX, y: team.minY)
            bottomBar
                .frame(width: max(0, log.width - elbowW), height: LCARSSpec.bar)
                .offset(x: log.minX, y: log.maxY - LCARSSpec.bar)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// [CLOSE][AWAY TEAM M1 · LEADER], the segment in the TEAM elbow's color and flush at its arm.
    private var topBar: some View {
        HStack(spacing: LCARSSpec.segmentGap) {
            LEndCap(theme: theme, word: "CLOSE", edge: .leading, action: onClose)
            LBarSegments(theme: theme,
                         segments: LCARSFrameBar.resolve([LBarSegment(text.topBar, role: "railCore")], elbowHex: teamHex),
                         leadingCap: false, trailingCap: false)
        }
    }

    /// [cap][LEADER · TEAM LEADER], the segment in the LOG elbow's color and flush at its arm.
    private var bottomBar: some View {
        let main = LCARSFrameBar.resolve([LBarSegment(text.bottomBar, role: "railAtmos")], elbowHex: logHex)
        return LBarSegments(theme: theme, segments: [LBarSegment("", role: "cap", width: LCARSSpec.capMinWidth)] + main,
                            leadingCap: true, trailingCap: false)
    }

    /// The selected card's connector: accent, 14 tall, from the side panel into the TEAM rail panel,
    /// or a 14-pt rounded cap when detached/shifted in an outer lane.
    private var bridge: some View {
        let barY = DebriefFrame.bridgeY(anchorY: anchorY, frameTop: frame.minY, teamHeight: team.height,
                                        frameHeight: frame.height)
        let x = team.maxX - DebriefFrame.bridgeOverlap
        let detached = connectorStyle == .stubAndCap
        let width = detached ? (TodoArm.detachedCapLength + DebriefFrame.bridgeOverlap + inset) : max(0, windowRight - x)
        let shape = LSegmentShape(first: false, last: detached, radius: LCARSSpec.bridgeHeight / 2)
        return Color.clear
            .surface(theme, theme.hexValue("accent"), shape)
            .frame(width: width, height: LCARSSpec.bridgeHeight)
            .offset(x: x, y: barY - LCARSSpec.bridgeHeight / 2)
    }

    /// TEAM under the top elbow and LOG above the bottom one, code top-left and label bottom-left.
    private var railLabels: some View {
        let rail = DebriefFrame.rail
        let elbowH = DebriefFrame.elbowHeight
        return ZStack(alignment: .topLeading) {
            DebriefRailLabel(theme: theme, hex: teamHex, code: text.missionID, label: "TEAM")
                .frame(width: rail, height: max(0, team.height - elbowH))
                .offset(x: team.maxX - rail, y: team.minY + elbowH)
            DebriefRailLabel(theme: theme, hex: logHex, code: text.logCode, label: "LOG")
                .frame(width: rail, height: max(0, log.height - elbowH))
                .offset(x: log.maxX - rail, y: log.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A 40-wide right-rail panel's words over its elbow's fill: the code at the top left, the label at the
/// bottom left, in the ink for the fill.
private struct DebriefRailLabel: View {
    let theme: Theme
    let hex: String
    let code: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(code.uppercased()).font(lfont(10, 600)).tracking(0.6).lineLimit(1)
            Spacer(minLength: 0)
            Text(label.uppercased()).font(lfont(12, 700)).tracking(0.6).lineLimit(1)
        }
        .minimumScaleFactor(0.7)
        .padding(5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(theme.outline ? Color(hex: hex) : theme.r2Ink(onHex: hex))
    }
}
