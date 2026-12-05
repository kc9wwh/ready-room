import Foundation

/// Where one request stands, for the MISSIONS list.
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

/// One line: runs of whitespace (newlines included) become one space, trimmed.
func missionTitle(_ said: String) -> String {
    said.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}
