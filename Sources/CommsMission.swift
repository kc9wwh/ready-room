import Foundation

/// Where one request stands, and so where the mission it's part of stands, for the MISSIONS list.
enum MissionStatus: Equatable {
    case active, waiting, done, denied, fault, ended

    var code: String {
        switch self {
        case .active: return "ACT"
        case .waiting: return "WAIT"
        case .done: return "DONE"
        case .denied: return "DENIED"
        case .fault: return "FAULT"
        case .ended: return "ENDED"
        }
    }

    var isFinished: Bool {
        switch self {
        case .done, .denied, .fault, .ended: return true
        case .active, .waiting: return false
        }
    }
}

/// One conversation, one MISSIONS row: everything said from NEW MISSION (or, with `newSessionDaily`, the day's
/// first word) to the next. Earlier missions stay in the list after NEW MISSION.
struct CommsMission: Identifiable, Equatable {
    let id: Int
    /// The first thing you said, on one line.
    let title: String
    /// When it began, for the daily rollover.
    let started: Date
    /// How many times you've spoken in it.
    var steps = 1
    /// Its latest step's status.
    var status: MissionStatus = .active
}

/// The MISSIONS header: rows still going (active, or waiting on a yes or no) and rows finished, however they ended.
struct MissionCounts: Equatable {
    let active: Int
    let finished: Int

    init(active: Int, finished: Int) {
        self.active = active
        self.finished = finished
    }

    init(_ statuses: [MissionStatus]) {
        let finished = statuses.filter(\.isFinished).count
        self.init(active: statuses.count - finished, finished: finished)
    }

    var label: String { "\(active) ACTIVE · \(finished) FINISHED" }
}

/// One line: runs of whitespace (newlines included) become one space, trimmed.
func missionTitle(_ said: String) -> String {
    said.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}
