import SwiftUI

/// The terminal panel's R2 frame: a 40 right rail whose top elbow runs into the top bar
/// ([CLOSE][PIN][TITLE · cwd]), session tabs as rail panels, and a quick panel in the QUICK pill's color whose
/// elbow runs into the bottom bar ([cap][status][cols × rows · shell · UTF-8]). The shell casts one shadow.
struct TerminalPanelFrame<Content: View>: View {
    @ObservedObject var model: Model
    @ObservedObject var tabs: TerminalTabsModel
    var onClose: (() -> Void)? = nil
    var arm: TodoArm? = nil
    var contentShown = true
    var pinned = false
    var onTogglePin: (() -> Void)? = nil
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer

    private var rail: CGFloat { TerminalRailLayout.rail }
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: TerminalRailLayout.rail) }

    var body: some View {
        let t = model.theme
        let inset = PanelBackdrop.inset(model.cfg)
        let insets = TerminalMetrics.contentInsets(rail: rail)
        if layer == .underlay {
            Color.clear.background { backdrop }
        } else {
            ZStack(alignment: .topLeading) {
                if !model.cfg.glass.on {
                    // No glass: keep a dark backing so terminal text stays readable.
                    Color.black
                        .padding(.top, TerminalMetrics.frameBarHeight)
                        .padding(.bottom, TerminalMetrics.frameBarHeight)
                        .padding(.leading, LCARSMetrics.capRadius)
                        .padding(.trailing, rail)
                        .opacity(contentShown ? 1 : 0)
                        .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
                        .allowsHitTesting(false)
                }

                content
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
                    .padding(.leading, insets.left)
                    .padding(.trailing, insets.right)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)

                GeometryReader { g in
                    shell(t: t, size: g.size, inset: inset)
                }
                .compositingGroup().modifier(Raised())
                if let arm, arm.stacked, let targetY = arm.targetY, targetY - arm.y >= 1 {
                    // Cover the vertical Raised() shadow cast across Slack's horizontal bar at the T-junction.
                    GeometryReader { g in
                        Rectangle().fill(Color(hex: t.hexValue(TerminalMetrics.quickRole)))
                            .frame(width: inset + arm.length, height: FlyoutWindow.barHeight)
                            .offset(x: g.size.width, y: targetY - inset - FlyoutWindow.barHeight / 2)
                    }
                    .allowsHitTesting(false)
                }
            }
            .padding(inset)
            .background { backdrop }
            .background { bodyShape.fill(clickCatcher).padding(.leading, LCARSMetrics.capRadius) }
            .foregroundColor(t("text"))
        }
    }

    /// Every frame piece in the frame's own points, so the composited shell shadows them once.
    private func shell(t: Theme, size: CGSize, inset: CGFloat) -> some View {
        let w = size.width, h = size.height
        let topHex = t.hexValue("railCore")
        let quickHex = t.hexValue(TerminalMetrics.quickRole)
        let active = tabs.activeTab?.session
        return ZStack(alignment: .topLeading) {
            if let arm {
                // The bridge from the QUICK pill into the quick panel, curving down when displaced above Slack.
                let path = TerminalGeometry.connectorPath(
                    railX: w, inset: inset, armLength: arm.length,
                    barY: arm.y - inset, targetY: (arm.targetY ?? arm.y) - inset,
                    stacked: arm.stacked
                )
                Path(path).fill(Color(hex: quickHex)).allowsHitTesting(false)
            }
            LElbowView(theme: t, hex: topHex, rail: rail, top: .elbow, bottom: .square, mirrored: true)
                .frame(width: armEnd, height: LCARSElbow.height)
                .offset(x: w - armEnd)
                .allowsHitTesting(false)
            topBar(t: t, topHex: topHex, session: active)
                .frame(width: max(0, w - armEnd), height: TerminalMetrics.frameBarHeight)
            TerminalRailPanels(theme: t, tabs: tabs, frameSize: size)
                .offset(x: w - armEnd)
            TerminalStatusBar(theme: t, session: active, quickHex: quickHex, width: max(0, w - armEnd))
                .frame(width: max(0, w - armEnd), height: TerminalMetrics.frameBarHeight)
                .offset(y: h - TerminalMetrics.frameBarHeight)
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }

    private func topBar(t: Theme, topHex: String, session: TerminalSession?) -> some View {
        HStack(spacing: LCARSSpec.segmentGap) {
            LEndCap(theme: t, word: "CLOSE", edge: .leading) { onClose?() }
                .help("Close every session")
            if let onTogglePin {
                Button(action: onTogglePin) {
                    Text("PIN").font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(height: TerminalMetrics.frameBarHeight)
                        .lcarsFill(t, t.hexValue(pinned ? "pillNow" : "railAgenda"), lit: pinned || !t.outline,
                                   Rectangle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDim())
                .help(pinned ? "Pinned: floats above other apps. Click to unpin" : "Pin: keep floating above other apps")
            }
            TerminalTopTitle(theme: t, session: session, home: tabs.home, hex: topHex)
        }
    }

    private var bodyShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                               bottomTrailingRadius: TerminalMetrics.elbow, topTrailingRadius: TerminalMetrics.elbow)
    }

    /// The glass, cut to the frame's outline, with a darker shade over it so terminal text stays readable.
    private var backdrop: some View {
        let glass = model.cfg.glass.on
        let elbow = LCARSSpec.outerElbow(rail: TerminalRailLayout.rail)
        let radii = TodoGeometry.outline(railOnRight: true, elbow: elbow, cap: LCARSMetrics.capRadius)
        let outline = UnevenRoundedRectangle(topLeadingRadius: radii.topLeading, bottomLeadingRadius: radii.bottomLeading,
                                             bottomTrailingRadius: radii.bottomTrailing, topTrailingRadius: radii.topTrailing)
        return ZStack {
            PanelBackdrop(cfg: model.cfg, elbow: elbow, cap: glass ? 0 : LCARSMetrics.capRadius,
                          legacyRadius: 40, railOnRight: true)
            if glass && layer != .content {
                outline.fill(Color(hex: TerminalMetrics.gridShadeHex).opacity(TerminalMetrics.gridShade))
            }
        }
        .padding(.leading, glass ? LCARSMetrics.capRadius : 0)
    }
}

/// The top bar's title segment: TERMINAL and the session's working directory, in the elbow's color
/// and flush with its arm.
struct TerminalTopTitle: View {
    let theme: Theme
    let session: TerminalSession?
    let home: String
    let hex: String

    var body: some View {
        TerminalSessionObserver(session: session) { session in
            let title = TerminalBarText.title("TERMINAL",
                                              cwd: session?.cwd, home: home)
            LBarSegments(theme: theme, segments: [LBarSegment(title, role: "railCore", hex: hex)],
                         leadingCap: false, trailingCap: false)
                .help(title)
        }
    }
}

/// The bottom bar: an end cap, the last command's status, and the size readout in the quick panel's color,
/// flush with the bottom elbow's arm.
struct TerminalStatusBar: View {
    let theme: Theme
    let session: TerminalSession?
    let quickHex: String
    let width: CGFloat

    var body: some View {
        TerminalSessionObserver(session: session) { session in
            LBarSegments(theme: theme, segments: segments(session), leadingCap: true, trailingCap: false)
                .allowsHitTesting(false)
        }
    }

    private func segments(_ session: TerminalSession?) -> [LBarSegment] {
        let status = TerminalBarText.status(title: session?.screen.title ?? "", exit: session?.screen.lastExitStatus,
                                            idle: "ZSH")
        let size = TerminalBarText.size(cols: session?.screen.cols ?? 0, rows: session?.screen.rows ?? 0,
                                        shell: TerminalShell.path)
        let statusWidth = min(258, max(90, (width - LCARSSpec.capMinWidth - 2 * LCARSSpec.segmentGap) * 0.38))
        return [LBarSegment("", role: "cap", width: LCARSSpec.capMinWidth),
                LBarSegment(status, role: "railAgenda", width: statusWidth),
                LBarSegment(size, role: TerminalMetrics.quickRole, hex: quickHex)]
    }
}

/// Redraws `content` whenever the session publishes, or draws it once with nil when there's no session.
struct TerminalSessionObserver<Content: View>: View {
    let session: TerminalSession?
    @ViewBuilder let content: (TerminalSession?) -> Content

    var body: some View {
        if let session {
            Observed(session: session, content: content)
        } else {
            content(nil)
        }
    }

    private struct Observed: View {
        @ObservedObject var session: TerminalSession
        let content: (TerminalSession?) -> Content

        var body: some View { content(session) }
    }
}
