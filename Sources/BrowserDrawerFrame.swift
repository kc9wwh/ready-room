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
    let onRetract: () -> Void

    private let rail = LCARSSpec.railFlyout
    private var armEnd: CGFloat { LCARSElbow.armEnd(rail: LCARSSpec.railFlyout) }
    private var elbow: CGFloat { LCARSSpec.outerElbow(rail: LCARSSpec.railFlyout) }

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
        .background { PanelBackdrop(cfg: model.cfg, elbow: elbow) }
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
            pages(t: t, in: page)
            if store.library == .drawer {
                BrowserLibraryView(theme: t, store: store, window: .drawer, columns: 3)
                    .frame(width: page.width, height: page.height)
                    .clipShape(Rectangle())
                    .offset(x: page.minX, y: page.minY)
            }
        }
    }

    /// One page, or SPLIT's two with the frame divider between.
    @ViewBuilder
    private func pages(t: Theme, in page: CGRect) -> some View {
        if let second = store.splitTab {
            let (a, b) = BrowserDrawerGeometry.splitPanes(page, ratio: store.splitRatio)
            BrowserPage(theme: t, engine: store.engine, tab: store.drawer.active)
                .frame(width: a.width, height: a.height).offset(x: a.minX, y: a.minY)
            BrowserPage(theme: t, engine: store.engine, tab: second)
                .frame(width: b.width, height: b.height).offset(x: b.minX, y: b.minY)
        } else {
            BrowserPage(theme: t, engine: store.engine, tab: store.drawer.active)
                .frame(width: page.width, height: page.height).offset(x: page.minX, y: page.minY)
        }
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
        let on = tab.id == store.drawer.activeID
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
