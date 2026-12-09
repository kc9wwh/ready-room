import Foundation

/// The tab strip's order: which tabs exist, which one is active, and who takes over when one closes.
/// Pure state, so the rules are testable without windows or PTYs.
struct TerminalTabOrder: Equatable {
    private(set) var ids: [Int] = []
    private(set) var active: Int?
    private var next = 1
    /// Each tab's place on the rail; a lower rank sits higher.
    private var ranks: [Int: Int] = [:]

    var isEmpty: Bool { ids.isEmpty }

    /// Adds a tab and makes it active. Ranked tabs sit in rank order, after any of the same rank; unranked
    /// ones append. Ids are never reused, so a tab keeps its number.
    mutating func open(rank: Int = .max) -> Int {
        let id = next
        next += 1
        let index = ids.firstIndex { (ranks[$0] ?? .max) > rank } ?? ids.count
        ids.insert(id, at: index)
        ranks[id] = rank
        active = id
        return id
    }

    /// Makes `id` active if it exists; anything else is ignored.
    mutating func activate(_ id: Int) {
        guard ids.contains(id) else { return }
        active = id
    }

    /// Removes `id`. A closed active tab hands the strip to its right neighbor, else its left.
    /// Returns false for an id that isn't a tab.
    @discardableResult
    mutating func close(_ id: Int) -> Bool {
        guard let index = ids.firstIndex(of: id) else { return false }
        let wasActive = active == id
        ids.remove(at: index)
        ranks[id] = nil
        if wasActive {
            active = ids.isEmpty ? nil : ids[min(index, ids.count - 1)]
        }
        return true
    }

    /// Closes the active tab, if there is one.
    @discardableResult
    mutating func closeActive() -> Bool {
        guard let active else { return false }
        return close(active)
    }
}
