import SwiftUI

/// The web rail's R2 frame (v1): a 40 left rail whose top elbow runs into the top bar
/// ([WEB · page][EXPAND ▸][HIDE]), pinned launchers and tabs as rail panels, and a bottom elbow holding
/// LIBRARY ▴ that runs into the quick-links bar. The toolbar and the page sit inside. The shell casts one shadow.
struct BrowserRailFrame: View {
    @ObservedObject var model: Model
    @ObservedObject var store: BrowserStore
    var arm: TodoArm? = nil
    var contentShown = true
    let onHide: () -> Void

    @Environment(\.glassLayer) private var layer

    private let rail = BrowserRailLayout.rail
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: BrowserRailLayout.rail) }
    private var elbow: CGFloat { LCARSSpec.outerElbow(rail: BrowserRailLayout.rail) }

    var body: some View {
        let t = model.theme
        if layer == .underlay {
            Color.clear.background { backdrop }
        } else {
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    shell(t: t, size: g.size).compositingGroup().modifier(Raised())
                    inside(t: t, size: g.size)
                        .opacity(contentShown ? 1 : 0)
                        .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
                }
            }
            .background { backdrop }
            .background(RoundedRectangle(cornerRadius: elbow).fill(clickCatcher))
            .foregroundColor(t("text"))
        }
    }

    /// The toolbar, and the Library over the page when it's out. The page itself is laid over the frame by
    /// the flyout's root, outside the scaled frame, so the engine's view isn't scaled.
    private func inside(t: Theme, size: CGSize) -> some View {
        let bar = BrowserRailGeometry.toolbarRect(frame: size)
        let page = BrowserRailGeometry.pageRect(frame: size)
        return ZStack(alignment: .topLeading) {
            BrowserToolbar(theme: t, store: store, window: .rail, height: bar.height)
                .frame(width: bar.width, height: bar.height)
                .offset(x: bar.minX, y: bar.minY)
            if store.library == .rail {
                BrowserLibraryView(theme: t, store: store, window: .rail, columns: 2)
                    .frame(width: page.width, height: page.height)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 24,
                                                      bottomTrailingRadius: 4, topTrailingRadius: 4))
                    .offset(x: page.minX, y: page.minY)
            }
        }
    }

    private func shell(t: Theme, size: CGSize) -> some View {
        let w = size.width, h = size.height
        let topHex = t.hexValue("cap")
        let bottomHex = t.hexValue("railAgenda")
        return ZStack(alignment: .topLeading) {
            if let arm {
                // The bridge from the WEB row, 4 pt into the rail so there's no seam.
                Rectangle().fill(t("pillNow"))
                    .frame(width: arm.length + 4, height: FlyoutWindow.barHeight)
                    .offset(x: -arm.length, y: arm.y - FlyoutWindow.barHeight / 2)
                    .allowsHitTesting(false)
            }
            LElbowView(theme: t, hex: topHex, rail: rail, top: .elbow, bottom: .square)
                .frame(width: armEnd, height: LCARSElbow.height)
                .allowsHitTesting(false)
            topBar(t: t, hex: topHex)
                .frame(width: max(0, w - armEnd), height: LCARSSpec.bar)
                .offset(x: armEnd)
            BrowserRailPanels(theme: t, store: store, height: h)
            LElbowView(theme: t, hex: bottomHex, rail: rail, top: .square, bottom: .elbow)
                .frame(width: armEnd, height: LCARSElbow.height)
                .offset(y: h - LCARSElbow.height)
                .allowsHitTesting(false)
            libraryButton(t: t, hex: bottomHex)
                .offset(y: h - LCARSElbow.height)
            BrowserLinkBar(theme: t, links: store.quickLinks, elbowHex: bottomHex) { store.follow($0, in: .rail) }
                .frame(width: max(0, w - armEnd), height: LCARSSpec.bar)
                .offset(x: armEnd, y: h - LCARSSpec.bar)
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }

    private func topBar(t: Theme, hex: String) -> some View {
        let tab = store.rail.active
        let title = tab.map { "WEB · " + BrowserAddress.label($0) } ?? "WEB"
        return HStack(spacing: LCARSSpec.segmentGap) {
            LBarSegments(theme: t, segments: [LBarSegment(title, role: "cap", hex: hex)],
                         leadingCap: false, trailingCap: false)
                .help(tab?.url?.absoluteString ?? "")
            BrowserBarButton(theme: t, word: "EXPAND ▸", role: "pillNext", enabled: true) { store.expandActive() }
                .fixedSize()
                .help("Open this page in the full browser drawer (⌃⌥B)")
            LEndCap(theme: t, word: "HIDE", edge: .trailing, action: onHide)
                .help("Hide the rail (Esc). Tabs stay open")
        }
    }

    /// LIBRARY ▴ in the bottom elbow's arm, the word right-aligned over the curve.
    private func libraryButton(t: Theme, hex: String) -> some View {
        Button { store.toggleLibrary(in: .rail) } label: {
            VStack(alignment: .trailing, spacing: 0) {
                Spacer(minLength: 0)
                Text(store.library == .rail ? "LIBRARY ▾" : "LIBRARY ▴").font(lfont(12, 700)).tracking(0.7)
                    .lineLimit(1).fixedSize()
                    .frame(height: LCARSSpec.bar)
            }
            .foregroundColor(t.outline ? Color(hex: hex) : t.r2Ink(onHex: hex))
            .padding(.trailing, 6)
            .frame(width: armEnd, height: LCARSElbow.height, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help("Bookmarks")
    }

    private var backdrop: some View { PanelBackdrop(cfg: model.cfg, elbow: elbow) }
}

/// The rail below the top elbow: pinned launchers (⌘1-5), the TABS divider, a panel per tab, and +.
struct BrowserRailPanels: View {
    let theme: Theme
    @ObservedObject var store: BrowserStore
    let height: CGFloat

    var body: some View {
        let items = BrowserRail.items(launchers: store.launchers, tabs: store.rail)
        let frames = BrowserRailLayout.frames(items: items, height: height)
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(items, frames)), id: \.0.key) { item, frame in
                BrowserRailButton(theme: theme, item: item, labelled: labelled(item, frame.height),
                                  onClose: close(item.kind), onMove: move(item.kind)) { act(item.kind) }
                    .frame(width: frame.width, height: frame.height)
                    .offset(y: frame.minY)
            }
        }
        .frame(width: BrowserRailLayout.rail, height: height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.15), value: items)
    }

    /// Launchers always show their name; a squeezed tab shows only its number.
    private func labelled(_ item: BrowserRailItem, _ height: CGFloat) -> Bool {
        if case .launcher = item.kind { return true }
        return height >= BrowserRailLayout.labelledHeight
    }

    private func act(_ kind: BrowserRailItem.Kind) {
        switch kind {
        case .launcher(let i): store.launch(i, in: .rail)
        case .tab(let id): store.activate(id, in: .rail)
        case .add: store.open(nil, in: .rail)
        case .divider: break
        }
    }

    private func close(_ kind: BrowserRailItem.Kind) -> (() -> Void)? {
        guard case .tab(let id) = kind else { return nil }
        return { store.close(id, in: .rail) }
    }

    private func move(_ kind: BrowserRailItem.Kind) -> (() -> Void)? {
        guard case .tab(let id) = kind else { return nil }
        return {
            store.move(id, to: .drawer)
            store.onShowDrawer?()
        }
    }
}

/// One rail panel: the code at the top, the label at the bottom, both on the open (right) side. Right-click
/// a tab to close it or move it to the drawer.
struct BrowserRailButton: View {
    let theme: Theme
    let item: BrowserRailItem
    var labelled = true
    var onClose: (() -> Void)? = nil
    var onMove: (() -> Void)? = nil
    let action: () -> Void

    var body: some View {
        if item.kind == .divider {
            Text(item.label).font(lfont(10, 600)).tracking(0.8).lineLimit(1)
                .foregroundColor(theme("dim"))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 2)
        } else {
            button
        }
    }

    private var isAdd: Bool { item.kind == .add }

    private var button: some View {
        let hex = theme.hexValue(item.role)
        return Button(action: action) {
            VStack(alignment: .trailing, spacing: 0) {
                if !item.code.isEmpty { Text(item.code).font(lfont(10, 600)).tracking(0.8) }
                if labelled || isAdd {
                    Spacer(minLength: 2)
                    Text(item.label).font(isAdd ? .system(size: 17, weight: .bold) : lfont(11, 700))
                        .tracking(isAdd ? 0 : 0.4).truncationMode(.tail)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isAdd ? .center : .topTrailing)
            .lcarsFill(theme, hex, lit: item.role == "accent" || !theme.outline, Rectangle())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help(tooltip)
        .contextMenu {
            if let onMove { Button("Move to Drawer", action: onMove) }
            if let onClose { Button("Close Tab", action: onClose) }
        }
    }

    private var tooltip: String {
        switch item.kind {
        case .launcher: return "\(item.label.capitalized) (\(item.code))"
        case .add: return "New tab (⌘T)"
        case .tab: return "\(item.label.capitalized). Right-click to close or move"
        case .divider: return ""
        }
    }
}
