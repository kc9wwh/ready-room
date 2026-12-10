import SwiftUI

/// The drawer down over the stand-in wallpaper, `notch` drawn black at the top when the scene has one.
struct DrawerScene: View {
    let model: Model
    let store: BrowserStore
    let state: BrowserDrawerState
    let size: CGSize
    let drawer: CGRect
    var notch: ClosedRange<CGFloat>? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            wallpaper
            BrowserDrawerRoot(model: model, store: store, state: state)
                .frame(width: drawer.width + 2 * Reveal.margin, height: drawer.height + Reveal.margin)
                .offset(x: drawer.minX - Reveal.margin, y: drawer.minY)
            if let notch {
                UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 10, bottomTrailingRadius: 10,
                                       topTrailingRadius: 0)
                    .fill(Color.black)
                    .frame(width: notch.upperBound - notch.lowerBound, height: 32)
                    .offset(x: notch.lowerBound)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }
}

/// The handle alone at the top center of an empty desktop.
struct HandleScene: View {
    let model: Model
    let store: BrowserStore
    let state: BrowserDrawerState

    var body: some View {
        ZStack(alignment: .top) {
            wallpaper
            BrowserDrawerHandle(model: model, store: store, state: state)
                .frame(width: BrowserDrawerGeometry.handleSize.width, height: BrowserDrawerGeometry.handleSize.height)
        }
        .frame(width: 600, height: 120)
    }
}

@MainActor
func writePNG(_ view: some View, size: CGSize, to path: String) {
    let rep = renderRep(view, size: size, scale: 2)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
}

@MainActor
func renderDrawerScenes(out: String) {
    let model = demoModel()
    let desk = CGSize(width: 1320, height: 860)
    let drawer = CGRect(x: 40, y: 0, width: 1240, height: 800)

    func scene(_ name: String, split: Bool = false, library: Bool = false, focus: BrowserPane = .left,
               ratio: CGFloat = 0.5) {
        let store = demoStore(.drawer, titles: drawerTabs, active: 0)
        if split {
            store.toggleSplit()
            store.dragSplit(translation: (ratio - 0.5) * 900, width: 900)
            store.endSplitDrag()
            store.focusPane(focus)
        }
        if library { store.library = .drawer }
        let state = BrowserDrawerState()
        state.phase = .open
        state.pageReady = true
        writePNG(DrawerScene(model: model, store: store, state: state, size: desk, drawer: drawer), size: desk,
                 to: "\(out)/browser-drawer-\(name).png")
    }
    scene("open")
    scene("split", split: true, focus: .right, ratio: 0.38)
    scene("library", library: true)

    let store = demoStore(.drawer, titles: drawerTabs, active: 0)
    let state = BrowserDrawerState()
    state.hotkey = "⌃⌥B"
    writePNG(HandleScene(model: model, store: store, state: state), size: CGSize(width: 600, height: 120),
             to: "\(out)/browser-drawer-handle.png")

    // A 14" laptop with the menu bar hidden: the top bar runs along the screen top around the notch.
    let laptop = BrowserScreen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                               visible: CGRect(x: 0, y: 0, width: 1512, height: 982), safeTop: 32,
                               auxLeft: CGRect(x: 0, y: 950, width: 660, height: 32),
                               auxRight: CGRect(x: 852, y: 950, width: 660, height: 32))
    let rect = BrowserDrawerGeometry.drawerRect(laptop)
    let flipped = CGRect(x: rect.minX, y: laptop.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    state.notchGap = BrowserDrawerGeometry.notchGap(in: rect, laptop)
    state.phase = .open
    state.pageReady = true
    writePNG(DrawerScene(model: model, store: store, state: state, size: laptop.frame.size, drawer: flipped,
                         notch: BrowserDrawerGeometry.notch(laptop)),
             size: laptop.frame.size, to: "\(out)/browser-drawer-notch.png")
}
