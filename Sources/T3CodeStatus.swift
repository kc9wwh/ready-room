import Foundation

/// The T3 CODE QUICK pill's state, from most to least urgent.
enum T3CodeQuickState: Equatable {
    case notRunning
    case running
    case approval
    case fault
    case done
}

/// The latest run for one T3 Code thread, as read from its local database.
struct T3CodeRun: Equatable {
    let threadID: String
    let runID: String
    let status: String
}

/// Everything the pill needs from a T3 Code database read.
struct T3CodeSnapshot: Equatable {
    let hasPendingRequest: Bool
    let latestRuns: [T3CodeRun]
}

/// Remembers which completed/failed runs have already been clicked away, per thread. The first
/// successful read seeds existing history so old completions don't turn the pill green on launch.
final class T3CodeAcknowledgementStore {
    private let defaults: UserDefaults
    private let keyPrefix: String
    private(set) var seeded: Bool
    private var acknowledged: [String: String]

    init(defaults: UserDefaults = .standard, keyPrefix: String = "t3CodeStatus") {
        self.defaults = defaults
        self.keyPrefix = keyPrefix
        self.seeded = defaults.bool(forKey: "\(keyPrefix).seeded")
        let raw = defaults.dictionary(forKey: "\(keyPrefix).acknowledged") ?? [:]
        self.acknowledged = raw.compactMapValues { $0 as? String }
    }

    func seed(_ runs: [T3CodeRun]) {
        for run in runs { acknowledged[run.threadID] = run.runID }
        persist()
        seeded = true
        defaults.set(true, forKey: "\(keyPrefix).seeded")
    }

    func acknowledge(_ runs: [T3CodeRun]) {
        for run in runs { acknowledged[run.threadID] = run.runID }
        persist()
    }

    func isAcknowledged(_ run: T3CodeRun) -> Bool {
        acknowledged[run.threadID] == run.runID
    }

    private func persist() {
        defaults.set(acknowledged, forKey: "\(keyPrefix).acknowledged")
    }
}

/// Applies the pill's precedence: approval, then an unseen fault, then an unseen completion,
/// then the steady blue running state.
final class T3CodeStatusTracker {
    private let store: T3CodeAcknowledgementStore
    private var lastSnapshot: T3CodeSnapshot?
    private var lastRunning = false
    private(set) var state: T3CodeQuickState = .notRunning

    init(store: T3CodeAcknowledgementStore) {
        self.store = store
    }

    @discardableResult
    func update(appRunning: Bool, snapshot: T3CodeSnapshot?) -> T3CodeQuickState {
        lastRunning = appRunning
        guard appRunning else {
            lastSnapshot = nil
            state = .notRunning
            return state
        }
        guard let snapshot else {
            lastSnapshot = nil
            state = .running
            return state
        }
        lastSnapshot = snapshot
        let terminal = Self.terminalRuns(in: snapshot)
        if !store.seeded { store.seed(terminal) }
        if snapshot.hasPendingRequest {
            state = .approval
        } else if terminal.contains(where: { $0.status == "failed" && !store.isAcknowledged($0) }) {
            state = .fault
        } else if terminal.contains(where: { $0.status == "completed" && !store.isAcknowledged($0) }) {
            state = .done
        } else {
            state = .running
        }
        return state
    }

    @discardableResult
    func acknowledge() -> T3CodeQuickState {
        if let snapshot = lastSnapshot {
            store.acknowledge(Self.terminalRuns(in: snapshot))
        }
        return update(appRunning: lastRunning, snapshot: lastSnapshot)
    }

    private static func terminalRuns(in snapshot: T3CodeSnapshot) -> [T3CodeRun] {
        snapshot.latestRuns.filter { $0.status == "completed" || $0.status == "failed" }
    }
}
