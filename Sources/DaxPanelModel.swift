import Combine
import Foundation

/// Where a pending approval came from: Dax's own turn, or an away mission.
enum PendingApprovalSource: Equatable {
    case dax
    case mission(id: String, leader: String?)
}

/// One tool permission waiting for Josh, from either Dax or an away mission.
struct PendingApprovalItem: Identifiable, Equatable {
    let id: String
    let source: PendingApprovalSource
    let request: PermissionRequest

    init(source: PendingApprovalSource, request: PermissionRequest) {
        self.source = source
        self.request = request
        switch source {
        case .dax: id = "dax:\(request.requestID)"
        case .mission(let missionID, _): id = "\(missionID):\(request.requestID)"
        }
    }
}

/// The Dax ops sub-panel: dispatch confirmations, structured relays, and the unified approval queue.
/// It holds display state only; CommsController decides when it floats and what closes it.
@MainActor
final class DaxPanelModel: ObservableObject {
    /// How long a dispatch confirmation keeps collecting more missions before it becomes a new card.
    static let dispatchMergeSeconds: TimeInterval = 30

    @Published private(set) var isOpen = false
    @Published private(set) var payload: DaxPanelPayload?
    @Published var pinned = false
    @Published private(set) var pendingApprovals: [PendingApprovalItem] = []

    /// The code block text last put on the clipboard, so its pill can say COPIED for a moment.
    @Published private(set) var copiedCodeText: String?

    /// Called whenever the panel is opened (by content or a new approval), so the controller can close the
    /// debrief display and terminal flyout that share the left slot.
    var onOpened: (() -> Void)?

    /// What each LOG exchange put on the panel, so its pill can bring it back.
    @Published private(set) var byMessage: [Int: DaxPanelPayload] = [:]

    /// The LOG exchange in flight, given by the controller: new content is filed under it.
    var messageID: (() -> Int?)?

    /// Whether new content may open the panel by itself, given by the controller: while a QUICK pane (Slack or
    /// the TUI) is out, content is filed for its LOG pill and the panel stays closed. Nil (renders, tests) means
    /// it may.
    var canAutoOpen: (() -> Bool)?

    /// Approval ids already shown: a re-sync with the same ones doesn't reopen a panel Josh closed.
    private var seenApprovalIDs: Set<String> = []

    var hasContent: Bool { payload != nil || !pendingApprovals.isEmpty }
    var hasPendingApprovals: Bool { !pendingApprovals.isEmpty }

    private var autoOpenAllowed: Bool { canAutoOpen?() ?? true }

    // MARK: Content

    func present(_ payload: DaxPanelPayload) {
        show(payload)
        guard isOpen || autoOpenAllowed else { return }
        isOpen = true
        onOpened?()
    }

    /// Sets the displayed content and files it under the exchange that caused it.
    private func show(_ payload: DaxPanelPayload) {
        self.payload = payload
        copiedCodeText = nil
        if let message = messageID?() { byMessage[message] = payload }
    }

    func noteCodeCopied(_ text: String) { copiedCodeText = text }

    func clearCodeCopied(matching text: String) {
        if copiedCodeText == text { copiedCodeText = nil }
    }

    /// A mission just launched: show a dispatch receipt, or add it to the one still fresh on screen.
    func recordMissionDispatch(id: String, title: String, description: String, leader: String?,
                               checklist: [String], now: Date = Date()) {
        if isOpen || payloadIsCurrentMessage, let current = payload, current.kind == .dispatch,
           now.timeIntervalSince(current.createdAt) < Self.dispatchMergeSeconds {
            var missionIDs = current.missionIDs
            if !missionIDs.contains(id) { missionIDs.append(id) }
            var items = current.checklist
            var texts = Set(items.map(\.text))
            for (index, raw) in checklist.enumerated() {
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, texts.insert(text).inserted else { continue }
                items.append(DaxPanelCheckItem(id: "\(id)-check-\(index)", text: text, checked: false, detail: nil))
            }
            let merged = DaxPanelPayload.sanitized(
                id: current.id, kind: .dispatch, title: current.title, subtitle: current.subtitle,
                missionIDs: missionIDs, fields: current.fields, checklist: items, items: current.items,
                links: current.links, code: current.code, createdAt: current.createdAt)
            show(merged)
        } else {
            let checks = checklist.enumerated().compactMap { index, raw -> DaxPanelCheckItem? in
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                return DaxPanelCheckItem(id: "\(id)-check-\(index)", text: text, checked: false, detail: nil)
            }
            present(DaxPanelPayload.sanitized(
                kind: .dispatch,
                title: title.isEmpty ? id : title,
                subtitle: description,
                missionIDs: [id],
                fields: leader.map { [DaxPanelField(label: "LEADER", value: $0, tone: .accent)] } ?? [],
                checklist: checks,
                createdAt: now))
        }
    }

    /// The content shown came from this exchange: a deferred dispatch merges into itself, not across turns.
    private var payloadIsCurrentMessage: Bool {
        guard let current = payload, let message = messageID?() else { return false }
        return byMessage[message]?.id == current.id
    }

    func toggleCheck(id: String) {
        guard var current = payload, let index = current.checklist.firstIndex(where: { $0.id == id }) else { return }
        current.checklist[index].checked.toggle()
        payload = current
    }

    // MARK: Messages

    /// Reopens the content one exchange put on the panel.
    func open(messageID: Int) {
        guard let content = byMessage[messageID] else { return }
        payload = content
        copiedCodeText = nil
        isOpen = true
        onOpened?()
    }

    // MARK: Approvals

    /// Rebuilds the approval queue (Dax first, then missions in card order) and opens the panel for a new one.
    func syncApprovals(dax: PermissionRequest?, missions: [AwayMission], questions: [String: [PermissionRequest]]) {
        var items: [PendingApprovalItem] = []
        if let dax { items.append(PendingApprovalItem(source: .dax, request: dax)) }
        for mission in missions {
            for request in questions[mission.id] ?? [] {
                items.append(PendingApprovalItem(source: .mission(id: mission.id, leader: mission.leader?.firstName),
                                                 request: request))
            }
        }
        pendingApprovals = items
        let ids = Set(items.map(\.id))
        let isNew = !ids.subtracting(seenApprovalIDs).isEmpty
        seenApprovalIDs = ids
        // Nothing left to show: don't leave an empty panel up.
        if items.isEmpty && payload == nil { close() }
        guard isNew else { return }
        // A new approval takes the panel over. Old content stays on its LOG exchange's pill.
        payload = nil
        // The queue and the sidebar's header still say it's waiting; a QUICK pane keeps the panel closed,
        // since the mission card has its own APPROVE and Dax's strip has EXPAND.
        guard isOpen || autoOpenAllowed else { return }
        isOpen = true
        onOpened?()
    }

    // MARK: Open & close

    /// Hides the panel but keeps the payload, so the sidebar's OPS pill can bring it back.
    func close() {
        isOpen = false
        pinned = false
    }

    func reopen() {
        guard hasContent else { return }
        isOpen = true
        onOpened?()
    }

    /// Forgets everything, as when COMMS is turned off.
    func clear() {
        payload = nil
        copiedCodeText = nil
        byMessage = [:]
        pendingApprovals = []
        seenApprovalIDs = []
        isOpen = false
        pinned = false
    }

    /// For offline renders (`tools/comms`) only.
    func stage(payload: DaxPanelPayload?, approvals: [PendingApprovalItem] = [], open: Bool = true, pinned: Bool = false) {
        self.payload = payload
        pendingApprovals = approvals
        seenApprovalIDs = Set(approvals.map(\.id))
        isOpen = open
        self.pinned = pinned
    }
}
