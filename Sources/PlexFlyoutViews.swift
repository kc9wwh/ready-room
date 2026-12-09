import SwiftUI

// The ON DECK flyout UI: shares FlyoutGrow and TodoPanelFrame with TASKS and COMMS.

struct PlexFlyoutRoot: View {
    @ObservedObject var model: Model
    @ObservedObject var library: PlexLibraryModel
    @ObservedObject var state: PlexFlyoutState
    var layer = GlassLayer.content
    let onSelect: (String, String) -> Void

    var body: some View {
        GeometryReader { g in
            let s = state.scale
            let r = state.panelRect
            ZStack(alignment: .topLeading) {
                Color.clear
                if state.drawn {
                    let arm = TodoArm(y: (state.anchorY - r.minY) / s, length: r.minX / s)
                    PlexLibraryPane(model: model, library: library, state: state, arm: arm, onSelect: onSelect)
                        .flyoutScaled(size: r.size, scale: s)
                        .modifier(FlyoutGrow(phase: state.phase, rect: r, anchorY: state.anchorY, scale: s))
                }
            }
            .animation(.easeOut(duration: FlyoutWindow.growDuration), value: state.drawn)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.glassLayer, layer)
    }
}

struct PlexLibraryPane: View {
    @ObservedObject var model: Model
    @ObservedObject var library: PlexLibraryModel
    @ObservedObject var state: PlexFlyoutState
    var arm: TodoArm? = nil
    let onSelect: (String, String) -> Void

    private var footerText: String {
        if !library.isSignedIn { return "PLEX AUTH REQUIRED" }
        let server = library.activeServer?.name.uppercased() ?? "PLEX"
        if library.isSearching {
            return "\(server) · \(library.displayedItems.count) RESULTS"
        }
        return "\(server) · \(library.items.count) ON DECK"
    }

    var body: some View {
        let t = model.theme
        TodoPanelFrame(theme: t, cfg: model.cfg, title: "ON DECK", footer: footerText, arm: arm,
                       contentShown: state.phase == .open, railOverride: t.hexValue("railAtmos"),
                       close: { state.close() }) {
            if library.isSignedIn {
                signedInBody(t)
            } else {
                signedOutBody(t)
            }
        }
    }

    @ViewBuilder
    private func signedOutBody(_ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("CONNECT YOUR PLEX ACCOUNT TO BROWSE ON DECK AND SEARCH YOUR LIBRARIES.")
                .font(lfont(14)).tracking(0.8)
                .foregroundColor(t("text"))
                .fixedSize(horizontal: false, vertical: true)

            if let pin = library.signingIn {
                VStack(alignment: .leading, spacing: 8) {
                    todoLabel("APPROVE READY ROOM IN YOUR BROWSER", t)
                    Text(pin.code)
                        .font(lfont(26, 700)).tracking(4)
                        .foregroundColor(t("accent"))
                    HStack(spacing: 6) {
                        LPill(theme: t, label: "OPEN BROWSER", role: "pillNext") {
                            library.openSignInBrowser()
                        }
                        LPill(theme: t, label: "CANCEL", lit: false) {
                            library.cancelSignIn()
                        }
                    }
                }
            } else {
                LPill(theme: t, label: library.loading ? "CONTACTING PLEX…" : "SIGN IN WITH PLEX",
                     role: "pillNow", enabled: !library.loading) {
                    library.startSignIn()
                }
            }

            if let err = library.error {
                Text(err).font(lfont(12)).tracking(0.8).foregroundColor(t("warn"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func signedInBody(_ t: Theme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if library.servers.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(library.servers) { srv in
                            let active = library.activeServer?.id == srv.id
                            LPill(theme: t, label: srv.name.uppercased(), role: "pillNext", lit: active) {
                                library.selectServer(srv.id)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 4) {
                TextField("SEARCH PLEX…", text: $library.query)
                    .textFieldStyle(.plain)
                    .font(lfont(15))
                    .foregroundColor(t("accent"))
                    .padding(.bottom, 2)
                    .overlay(alignment: .bottom) { Rectangle().fill(t("lineDim")).frame(height: 2) }
                    .onSubmit { library.runSearch() }

                LPill(theme: t, label: "GO", role: "pillNext",
                     enabled: !library.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    library.runSearch()
                }
                if library.isSearching {
                    LPill(theme: t, label: "CLEAR", lit: false) { library.clearSearch() }
                }
                LPill(theme: t, label: "↻", lit: false, enabled: !library.loading) {
                    if library.isSearching { library.runSearch() } else { library.refresh() }
                }
                LPill(theme: t, label: "OUT", lit: false) { library.signOut() }
            }

            Rectangle().fill(t("lineDim")).frame(height: 2)

            if let err = library.error {
                Text(err).font(lfont(12)).tracking(0.8).foregroundColor(t("warn"))
                    .fixedSize(horizontal: false, vertical: true)
            } else if library.loading && library.displayedItems.isEmpty {
                Text("SCANNING LIBRARY…").font(lfont(13)).tracking(0.9).foregroundColor(t("dim"))
            } else if library.displayedItems.isEmpty {
                Text(library.isSearching ? "NO MATCHES FOUND" : "NOTHING ON DECK")
                    .font(lfont(13)).tracking(0.9).foregroundColor(t("dim"))
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(library.displayedItems) { item in
                        itemRow(item, t: t)
                    }
                }
            }
        }
    }

    private func itemRow(_ item: PlexItem, t: Theme) -> some View {
        let serverID = library.activeServer?.id ?? ""
        let inProgress = item.progress != nil
        return Button {
            guard !serverID.isEmpty else { return }
            onSelect(serverID, item.id)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    LPill(theme: t, label: item.badge, role: inProgress ? "pillNow" : "pillNext", height: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.primaryTitle.uppercased())
                            .font(lfont(14, 600))
                            .foregroundColor(t("text"))
                            .lineLimit(1).truncationMode(.tail)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle.uppercased())
                                .font(lfont(11)).tracking(0.6)
                                .foregroundColor(t("dim"))
                                .lineLimit(1).truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !item.timeText.isEmpty {
                        Text(item.timeText)
                            .font(lfont(11)).tracking(0.6)
                            .foregroundColor(t("dim"))
                            .fixedSize()
                    }
                }
                if let progress = item.progress {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(t("dim").opacity(0.25))
                            Rectangle().fill(t("accent")).frame(width: g.size.width * CGFloat(progress))
                        }
                    }
                    .frame(height: 2)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
    }
}
