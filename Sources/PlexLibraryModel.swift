import AppKit
import Foundation

// Manages Plex authentication state, server selection, On Deck / Continue Watching items, and search.

@MainActor
final class PlexLibraryModel: ObservableObject {
    @Published var isSignedIn: Bool
    @Published var signingIn: PlexPin?
    @Published var servers: [PlexServer] = []
    @Published var selectedServerID: String?
    @Published var items: [PlexItem] = []
    @Published var searchResults: [PlexItem]?
    @Published var query = ""
    @Published var loading = false
    @Published var error: String?

    private var auth: PlexAuth
    private var workingURI: String?
    private var lastLoaded = Date.distantPast
    private var pollTimer: Timer?
    private var pollDeadline = Date.distantPast

    init() {
        let loaded = PlexAuthStore.load()
        auth = loaded
        isSignedIn = !(loaded.token ?? "").isEmpty
        selectedServerID = loaded.serverID
    }

    var activeServer: PlexServer? {
        if let selectedServerID, let match = servers.first(where: { $0.id == selectedServerID }) {
            return match
        }
        return servers.first
    }

    var displayedItems: [PlexItem] { searchResults ?? items }
    var isSearching: Bool { searchResults != nil }

    func loadIfNeeded() {
        guard isSignedIn else { return }
        if items.isEmpty || Date().timeIntervalSince(lastLoaded) > 60 {
            refresh()
        }
    }

    func refresh() {
        guard let token = auth.token, !token.isEmpty else {
            isSignedIn = false
            return
        }
        loading = true
        error = nil
        Task { [weak self] in
            guard let self else { return }
            do {
                if self.servers.isEmpty {
                    self.servers = try await PlexAPI.fetchServers(clientID: self.auth.clientID, token: token)
                }
                guard let server = self.activeServer else {
                    self.loading = false
                    self.error = PlexAPIError.noServers.localizedDescription
                    return
                }
                if self.selectedServerID != server.id {
                    self.selectedServerID = server.id
                    self.auth.serverID = server.id
                    PlexAuthStore.save(self.auth)
                }
                let result = try await PlexAPI.fetchOnDeck(server: server, clientID: self.auth.clientID, fallbackToken: token)
                self.items = result.items
                self.workingURI = result.workingURI
                self.lastLoaded = Date()
                self.loading = false
            } catch PlexAPIError.unauthorized {
                self.handleUnauthorized()
            } catch {
                self.loading = false
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription.uppercased()
            }
        }
    }

    func selectServer(_ id: String) {
        selectedServerID = id
        auth.serverID = id
        PlexAuthStore.save(auth)
        searchResults = nil
        workingURI = nil
        refresh()
    }

    func startSignIn() {
        cancelSignIn()
        error = nil
        loading = true
        let clientID = auth.clientID
        PlexAuthStore.save(auth)
        Task { [weak self] in
            guard let self else { return }
            do {
                let pin = try await PlexAPI.createPin(clientID: clientID)
                self.loading = false
                self.signingIn = pin
                self.pollDeadline = Date().addingTimeInterval(300)
                NSWorkspace.shared.open(PlexAPI.authURL(clientID: clientID, code: pin.code))
                self.startPolling(pin: pin)
            } catch {
                self.loading = false
                self.error = (error as? LocalizedError)?.errorDescription ?? "CAN'T REACH PLEX.TV"
            }
        }
    }

    func openSignInBrowser() {
        guard let pin = signingIn else { return }
        NSWorkspace.shared.open(PlexAPI.authURL(clientID: auth.clientID, code: pin.code))
    }

    func cancelSignIn() {
        pollTimer?.invalidate()
        pollTimer = nil
        signingIn = nil
    }

    func signOut() {
        cancelSignIn()
        auth.token = nil
        auth.serverID = nil
        PlexAuthStore.save(auth)
        isSignedIn = false
        servers = []
        selectedServerID = nil
        items = []
        searchResults = nil
        query = ""
        workingURI = nil
        lastLoaded = Date.distantPast
        loading = false
        error = nil
    }

    func runSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            searchResults = nil
            return
        }
        guard let token = auth.token, !token.isEmpty else { return }
        loading = true
        error = nil
        Task { [weak self] in
            guard let self else { return }
            do {
                if self.servers.isEmpty {
                    self.servers = try await PlexAPI.fetchServers(clientID: self.auth.clientID, token: token)
                }
                guard let server = self.activeServer else {
                    self.loading = false
                    self.error = PlexAPIError.noServers.localizedDescription
                    return
                }
                let uri: String
                if let existing = self.workingURI {
                    uri = existing
                } else {
                    let deck = try await PlexAPI.fetchOnDeck(server: server, clientID: self.auth.clientID, fallbackToken: token)
                    self.items = deck.items
                    self.workingURI = deck.workingURI
                    self.lastLoaded = Date()
                    uri = deck.workingURI
                }
                let serverToken = server.accessToken ?? token
                let hits = try await PlexAPI.search(query: q, serverURI: uri, token: serverToken, clientID: self.auth.clientID)
                self.searchResults = hits
                self.loading = false
            } catch PlexAPIError.unauthorized {
                self.handleUnauthorized()
            } catch {
                self.loading = false
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription.uppercased()
            }
        }
    }

    func clearSearch() {
        query = ""
        searchResults = nil
    }

    private func startPolling(pin: PlexPin) {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] t in
            Task { @MainActor in
                guard let self else {
                    t.invalidate()
                    return
                }
                guard self.signingIn == pin else {
                    t.invalidate()
                    return
                }
                if Date() >= self.pollDeadline {
                    self.cancelSignIn()
                    self.error = "PLEX SIGN-IN TIMED OUT"
                    return
                }
                if let token = try? await PlexAPI.checkPin(pin, clientID: self.auth.clientID) {
                    self.auth.token = token
                    PlexAuthStore.save(self.auth)
                    self.cancelSignIn()
                    self.isSignedIn = true
                    self.refresh()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func handleUnauthorized() {
        cancelSignIn()
        auth.token = nil
        PlexAuthStore.save(auth)
        isSignedIn = false
        servers = []
        items = []
        searchResults = nil
        workingURI = nil
        loading = false
        error = "PLEX SIGN-IN EXPIRED"
    }
}
