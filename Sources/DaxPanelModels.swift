import Foundation

/// What the Dax ops sub-panel is showing: a dispatch receipt, a blocking approval, a status brief or a relay.
enum DaxPanelKind: String, Codable, Equatable {
    case dispatch, approval, brief, status

    var barTitle: String {
        switch self {
        case .dispatch: return "AWAY TEAM DISPATCH"
        case .approval: return "APPROVAL REQUIRED"
        case .brief: return "STATUS BRIEF"
        case .status: return "OPS RELAY"
        }
    }
}

/// LCARS colour role for one piece of a payload.
enum DaxPanelTone: String, Codable, Equatable {
    case normal, accent, info, warn, alert, dim

    static func parse(_ raw: String?) -> DaxPanelTone {
        guard let raw else { return .normal }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return DaxPanelTone(rawValue: key) ?? .normal
    }
}

/// One label/value pair in the telemetry readout grid.
struct DaxPanelField: Codable, Equatable {
    let label: String
    let value: String
    let tone: DaxPanelTone
}

/// One tickable row in the interactive checklist.
struct DaxPanelCheckItem: Codable, Equatable, Identifiable {
    let id: String
    let text: String
    var checked: Bool
    let detail: String?
}

/// One tagged row in a scannable list.
struct DaxPanelListItem: Codable, Equatable, Identifiable {
    let id: String
    let tag: String?
    let text: String
    let tone: DaxPanelTone
}

/// One action chip: a URL, a file path, or `mission:<ID>` for the debrief display.
struct DaxPanelLink: Codable, Equatable {
    let label: String
    let target: String
}

/// One verbatim text block: a draft message, a command, SQL, an issue body. Shown whole in an inset
/// box and copied as plain text, markdown source and all.
struct DaxPanelCodeBlock: Codable, Equatable {
    let label: String?
    let text: String

    var displayLabel: String { (label ?? "TEXT").uppercased() }
}

/// Everything the ops sub-panel can show. Built by `sanitized`, which applies the caps below.
struct DaxPanelPayload: Codable, Equatable {
    static let titleLimit = 60, subtitleLimit = 100
    static let maxFields = 8, maxChecklist = 12, maxItems = 12, maxLinks = 6, maxMissions = 8
    static let codeLimit = 8000, codeLabelLimit = 32

    let id: String
    var kind: DaxPanelKind
    var title: String
    var subtitle: String?
    var missionIDs: [String]
    var fields: [DaxPanelField]
    var checklist: [DaxPanelCheckItem]
    var items: [DaxPanelListItem]
    var links: [DaxPanelLink]
    var code: DaxPanelCodeBlock?
    let createdAt: Date

    static func sanitized(id: String = UUID().uuidString, kind: DaxPanelKind, title: String, subtitle: String? = nil,
                          missionIDs: [String] = [], fields: [DaxPanelField] = [],
                          checklist: [DaxPanelCheckItem] = [], items: [DaxPanelListItem] = [],
                          links: [DaxPanelLink] = [], code: DaxPanelCodeBlock? = nil,
                          createdAt: Date = Date()) -> DaxPanelPayload {
        DaxPanelPayload(
            id: id,
            kind: kind,
            title: String(trimmed(title).prefix(titleLimit)),
            subtitle: trimmedOptional(subtitle, limit: subtitleLimit),
            missionIDs: unique(missionIDs.map(trimmed).filter { !$0.isEmpty }).prefix(maxMissions).map { $0 },
            fields: fields.compactMap { field in
                let label = trimmed(field.label), value = trimmed(field.value)
                guard !label.isEmpty || !value.isEmpty else { return nil }
                return DaxPanelField(label: label, value: value, tone: field.tone)
            }.prefix(maxFields).map { $0 },
            checklist: uniqueByID(checklist.compactMap { item in
                let text = trimmed(item.text)
                guard !text.isEmpty else { return nil }
                return DaxPanelCheckItem(id: item.id, text: text, checked: item.checked,
                                         detail: trimmedOptional(item.detail, limit: .max))
            }).prefix(maxChecklist).map { $0 },
            items: uniqueByID(items.compactMap { item in
                let text = trimmed(item.text)
                guard !text.isEmpty else { return nil }
                return DaxPanelListItem(id: item.id, tag: trimmedOptional(item.tag, limit: .max), text: text, tone: item.tone)
            }).prefix(maxItems).map { $0 },
            links: links.compactMap { link in
                let target = trimmed(link.target)
                guard !target.isEmpty else { return nil }
                return DaxPanelLink(label: trimmed(link.label), target: target)
            }.prefix(maxLinks).map { $0 },
            code: sanitizedCode(code),
            createdAt: createdAt
        )
    }

    /// Ends trimmed and length capped; line breaks and markdown inside are kept exactly, since the
    /// copy pill hands this text to the clipboard as-is.
    private static func sanitizedCode(_ block: DaxPanelCodeBlock?) -> DaxPanelCodeBlock? {
        guard let block else { return nil }
        let text = trimmed(block.text)
        guard !text.isEmpty else { return nil }
        return DaxPanelCodeBlock(label: trimmedOptional(block.label, limit: codeLabelLimit),
                                 text: String(text.prefix(codeLimit)))
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func trimmedOptional(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let clean = trimmed(text)
        guard !clean.isEmpty else { return nil }
        return String(clean.prefix(limit))
    }

    private static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }

    private static func uniqueByID<T: Identifiable>(_ list: [T]) -> [T] {
        var seen = Set<String>()
        return list.filter { seen.insert("\($0.id)").inserted }
    }
}
