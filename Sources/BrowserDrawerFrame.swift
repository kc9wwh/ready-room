import SwiftUI

/// The drawer's R2 frame (v2): two 40 rails whose top elbows run into one top bar of tabs
/// ([BROWSER][01 ...][02 ...][+][RETRACT ▴]), split around the notch when one is exposed, and whose bottom
/// elbows run into the quick-links bar ending in LIBRARY ▾. The toolbar and the page (or the split's two)
/// sit between. The shell casts one shadow.
struct BrowserDrawerFrame: View {
    @ObservedObject var model: Model
    @ObservedObject var store: BrowserStore
    /// The notch in the drawer's own x, when the top bar must leave it open.
    var notchGap: ClosedRange<CGFloat>? = nil
    var contentShown = true
    /// The window is fully open: the page may attach (see `BrowserPageGate`).
    var pageShown = true
    let onRetract: () -> Void

    private let rail = LCARSSpec.railFlyout
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: LCARSSpec.railFlyout) }
    private var elbow: CGFloat { LCARSSpec.outerElbow(rail: LCARSSpec.railFlyout) }

    /// The page's corners: a slight round under the toolbar, a deeper one at the bottom where it meets
    /// the inner elbow curves, so the live page reads as part of the frame instead of a square laid over it.
    static let pageShape = UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 28,
                                                 bottomTrailingRadius: 28, topTrailingRadius: 8)

    var body: some View {
        let t = model.theme
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                shell(t: t, size: g.size).compositingGroup().modifier(Raised())
                inside(t: t, size: g.size)
                    .opacity(contentShown ? 1 : 0)
                    .animation(.easeIn(duration: 0.1).delay(contentShown ? 0.2 : 0), value: contentShown)
            }
        }
        .background { PanelBackdrop(cfg: model.cfg, elbow: elbow, cap: elbow) }
        .background(RoundedRectangle(cornerRadius: elbow).fill(clickCatcher))
        .foregroundColor(t("text"))
    }

    private func inside(t: Theme, size: CGSize) -> some View {
        let bar = BrowserDrawerGeometry.toolbarRect(frame: size)
        let page = BrowserDrawerGeometry.pageRect(frame: size)
        let split = LGroupItem(store.split ? "UNSPLIT" : "SPLIT", role: "pillNow", alwaysLit: store.split) {
            store.toggleSplit()
        }
        return ZStack(alignment: .topLeading) {
            BrowserToolbar(theme: t, store: store, window: .drawer, height: bar.height,
                           extra: [split])
                .frame(width: bar.width, height: bar.height)
                .offset(x: bar.minX, y: bar.minY)
            if BrowserPageGate.canHost(open: pageShown, libraryOut: false) {
                pages(t: t, in: page)
            }
            if store.library == .drawer {
                BrowserLibraryView(theme: t, store: store, window: .drawer, columns: 3)
                    .frame(width: page.width, height: page.height)
                    .clipShape(Self.pageShape)
                    .offset(x: page.minX, y: page.minY)
            }
        }
    }

    /// One page, or SPLIT's two with the frame divider between.
    @ViewBuilder
    private func pages(t: Theme, in page: CGRect) -> some View {
        let content = CGRect(origin: .zero, size: page.size)
        ZStack(alignment: .topLeading) {
            if let second = store.splitTab {
                let (a, b) = BrowserDrawerGeometry.splitPanes(content, ratio: store.splitRatio)
                pane(t: t, tab: store.drawer.active, rect: a, pane: .left)
                pane(t: t, tab: second, rect: b, pane: .right)
                BrowserSplitDivider(theme: t, store: store, width: content.width, height: page.height, x: a.maxX)
            } else {
                BrowserPage(theme: t, engine: store.pageEngine(store.drawer.active, in: .drawer),
                            tab: store.drawer.active)
                    .frame(width: content.width, height: content.height)
            }
        }
        .frame(width: page.width, height: page.height, alignment: .topLeading)
        .clipShape(Self.pageShape)
        .offset(x: page.minX, y: page.minY)
    }

    /// A split page: the engine's live view (or standby), with an accent edge while its pane has the keys.
    private func pane(t: Theme, tab: BrowserTab?, rect: CGRect, pane: BrowserPane) -> some View {
        ZStack(alignment: .topLeading) {
            BrowserPage(theme: t, engine: store.pageEngine(tab, in: .drawer), tab: tab)
                .frame(width: rect.width, height: rect.height)
            if store.splitFocus == pane {
                Rectangle().strokeBorder(Color(hex: t.hexValue("accent")).opacity(0.85), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
        // Standby pages take clicks; a live WKWebView reports its own through the engine.
        .simultaneousGesture(TapGesture().onEnded { store.focusPane(pane) })
    }

    private func shell(t: Theme, size: CGSize) -> some View {
        let w = size.width, h = size.height
        let leftHex = t.hexValue("cap")
        let rightHex = t.hexValue("railAgenda")
        let barWidth = max(0, w - 2 * armEnd)
        return ZStack(alignment: .topLeading) {
            LElbowView(theme: t, hex: leftHex, rail: rail, top: .elbow, bottom: .elbow)
                .frame(width: armEnd, height: h)
                .allowsHitTesting(false)
            railLabel(t: t, hex: leftHex)
            LElbowView(theme: t, hex: rightHex, rail: rail, top: .elbow, bottom: .elbow, mirrored: true)
                .frame(width: armEnd, height: h)
                .offset(x: w - armEnd)
                .allowsHitTesting(false)
            BrowserDrawerTabBar(theme: t, store: store, leadHex: leftHex, width: barWidth,
                                notchGap: notchGap.map { ($0.lowerBound - armEnd)...($0.upperBound - armEnd) },
                                onRetract: onRetract)
                .frame(width: barWidth, height: LCARSSpec.bar)
                .offset(x: armEnd)
            BrowserLinkBar(theme: t, links: store.quickLinks, elbowHex: leftHex,
                           trailing: (store.library == .drawer ? "LIBRARY ▴" : "LIBRARY ▾",
                                      { store.toggleLibrary(in: .drawer) }),
                           endCap: false) { store.follow($0, in: .drawer) }
                .frame(width: barWidth, height: LCARSSpec.bar)
                .offset(x: armEnd, y: h - LCARSSpec.bar)
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }

    /// RR-01 and BROWSER on the left rail, under its elbow.
    private func railLabel(t: Theme, hex: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("RR-01").font(lfont(10, 600)).tracking(0.8)
            Text("WEB").font(lfont(12, 700)).tracking(0.6)
        }
        .foregroundColor(t.outline ? Color(hex: hex) : t.r2Ink(onHex: hex))
        .padding(.trailing, 5)
        .frame(width: rail, alignment: .trailing)
        .offset(y: LCARSElbow.height + 6)
        .allowsHitTesting(false)
    }
}

/// The draggable divider between SPLIT's two pages: a frame-colored bar with an accent grip.
private struct BrowserSplitDivider: View {
    let theme: Theme
    @ObservedObject var store: BrowserStore
    /// The content's width, so a drag is a share of it.
    let width: CGFloat
    let height: CGFloat
    let x: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(Color(hex: theme.hexValue("pillAllDay")))
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    Rectangle().fill(Color(hex: theme.hexValue("accent")))
                        .frame(width: 2, height: 18)
                }
            }
            .allowsHitTesting(false)
        }
        .frame(width: LCARSSpec.frameDivider, height: height)
        .offset(x: x)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { value in
                store.dragSplit(translation: value.translation.width,
                                width: max(1, width - LCARSSpec.frameDivider))
            }
            .onEnded { _ in store.endSplitDrag() })
        .help("Drag to resize the split")
    }
}

/// The drawer's top bar: the tabs as segments (the showing one lit), a + and RETRACT ▴. With a notch, the
/// tabs flank it and the bar leaves it open.
struct BrowserDrawerTabBar: View {
    let theme: Theme
    @ObservedObject var store: BrowserStore
    let leadHex: String
    let width: CGFloat
    /// The notch in the bar's own x.
    var notchGap: ClosedRange<CGFloat>? = nil
    let onRetract: () -> Void

    var body: some View {
        let tabs = store.drawer.tabs
        if let gap = notchGap, gap.lowerBound > 0, gap.upperBound < width {
            let split = BrowserDrawerGeometry.leftTabs(count: tabs.count)
            HStack(spacing: 0) {
                row(Array(tabs.prefix(split)), from: 0, lead: true, add: false, retract: false)
                    .frame(width: gap.lowerBound)
                Color.clear.frame(width: gap.upperBound - gap.lowerBound)
                row(Array(tabs.dropFirst(split)), from: split, lead: false, add: true, retract: true)
                    .frame(width: width - gap.upperBound)
            }
        } else {
            row(tabs, from: 0, lead: true, add: true, retract: true)
        }
    }

    private func row(_ tabs: [BrowserTab], from start: Int, lead: Bool, add: Bool, retract: Bool) -> some View {
        HStack(spacing: LCARSSpec.segmentGap) {
            if lead {
                // The elbow's own color, flush with its arm.
                Text("BROWSER").font(lfont(13, 700)).tracking(0.78).lineLimit(1)
                    .padding(.horizontal, 10).frame(height: LCARSSpec.bar)
                    .lcarsFill(theme, leadHex, lit: !theme.outline, Rectangle())
                    .fixedSize()
            }
            ForEach(Array(tabs.enumerated()), id: \.element.id) { i, tab in
                tabButton(tab, number: start + i + 1)
            }
            // The rest of the bar, so it reads as one bar whatever the tab count.
            Rectangle().fill(Color(hex: theme.hexValue("pillAllDay")))
                .frame(minWidth: 12, maxWidth: .infinity)
                .frame(height: LCARSSpec.bar)
            if add {
                BrowserBarButton(theme: theme, word: "+", role: "pillAllDay", enabled: store.drawer.canOpen) {
                    store.open(nil, in: .drawer)
                }
                .fixedSize()
                .help("New tab (⌘T)")
            }
            if retract {
                LEndCap(theme: theme, word: "RETRACT ▴", edge: .trailing, action: onRetract)
                    .fixedSize()
                    .help("Put the drawer away (Esc). Tabs stay open")
            }
        }
    }

    private func tabButton(_ tab: BrowserTab, number: Int) -> some View {
        let on = tab.id == store.drawer.activeID || (store.split && tab.id == store.splitSecond)
        let text = String(format: "%02d ", number) + BrowserAddress.label(tab)
        return Button { store.activate(tab.id, in: .drawer) } label: {
            Text(text).font(lfont(13, 700)).tracking(0.78).lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 10)
                .frame(maxWidth: on ? 220 : 170, alignment: .trailing)
                .frame(height: LCARSSpec.bar)
                .lcarsFill(theme, theme.hexValue(on ? "accent" : "pillNext"), lit: on || !theme.outline, Rectangle())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .help(tab.url?.absoluteString ?? "New tab")
        .contextMenu {
            Button("Move to Web Rail") { store.move(tab.id, to: .rail) }
            Button("Close Tab") { store.close(tab.id, in: .drawer) }
        }
    }
}
