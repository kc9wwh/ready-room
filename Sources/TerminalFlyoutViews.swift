import SwiftUI

/// The terminal flyout's SwiftUI content: a right-rail LCARS frame with a right-facing connector.
struct TerminalFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var state: TerminalFlyoutState
    let session: TerminalSession
    var layer = GlassLayer.content

    var body: some View {
        GeometryReader { _ in
            let s = state.scale
            let r = state.panelRect
            let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: TerminalMetrics.connector / s)
            ZStack(alignment: .topLeading) {
                Color.clear
                TerminalPanelFrame(model: model, onClose: { session.close() }, arm: arm, contentShown: state.phase == .open) {
                    TerminalView(session: session, bracketedPaste: session.screen.bracketedPaste) { session.close() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .flyoutScaled(size: r.size, scale: s)
                .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s))
            }
            .animation(.easeInOut(duration: 0.25), value: state.panelRect)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

/// Right-rail LCARS frame for the terminal panel.
struct TerminalPanelFrame<Content: View>: View {
    @ObservedObject var model: Model
    var onClose: (() -> Void)? = nil
    var arm: TodoArm? = nil
    var contentShown = true
    @ViewBuilder let content: Content

    @Environment(\.glassLayer) private var layer
    private let rail: CGFloat = 26
    private let elbow: CGFloat = 28
    private let bar: CGFloat = 20

    var body: some View {
        let t = model.theme
        if layer == .underlay {
            Color.clear.background { PanelBackdrop(cfg: model.cfg, elbow: elbow, railOnRight: true) }
        } else {
            ZStack(alignment: .topLeading) {
                shell(t.hexValue("railCore")).compositingGroup().modifier(Raised())
                content
                    .padding(.leading, 6).padding(.trailing, rail + 14)
                    .padding(.top, bar + 10).padding(.bottom, bar + 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .modifier(Halo())
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
            }
            .background { PanelBackdrop(cfg: model.cfg, elbow: elbow, railOnRight: true) }
            .background(RoundedRectangle(cornerRadius: elbow).fill(clickCatcher))
            .foregroundColor(t("text"))
        }
    }

    private func shell(_ railHex: String) -> some View {
        let t = model.theme
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                topBar(railHex)
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar(railHex)
            }
            Color.clear.frame(width: rail)
        }
        .background(alignment: .trailing) {
            Color.clear.frame(width: rail)
                .surface(t, railHex, UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                            bottomTrailingRadius: elbow, topTrailingRadius: elbow))
        }
        .background(alignment: .topTrailing) {
            if let arm {
                Color.clear
                    .frame(width: arm.length + rail / 2, height: FlyoutWindow.barHeight)
                    .surface(t, railHex)
                    .offset(x: rail / 2, y: arm.y - FlyoutWindow.barHeight / 2)
            }
        }
    }

    private func topBar(_ railHex: String) -> some View {
        let t = model.theme
        return HStack(spacing: 4) {
            Color.clear.frame(width: 30).surface(t, t.hexValue("cap"), endCap)
            Text("TERMINAL")
                .font(lfont(14, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(t, railHex)
            Button(action: { onClose?() }) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .frame(width: 30)
                    .frame(maxHeight: .infinity)
                    .surface(t, t.hexValue("cap"), endCap)
                    .contentShape(endCap)
            }
            .buttonStyle(PressDim())
            .help("Close (⌘W)")
        }
        .frame(height: bar)
    }

    private func bottomBar(_ railHex: String) -> some View {
        let t = model.theme
        return HStack(spacing: 4) {
            Text("zsh")
                .font(lfont(13, 600)).tracking(1).lineLimit(1)
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .surface(t, railHex)
            Color.clear.frame(width: 30).surface(t, t.hexValue("cap"), endCap)
        }
        .frame(height: bar)
    }

    private var endCap: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, bottomTrailingRadius: 0, topTrailingRadius: 0)
    }
}
