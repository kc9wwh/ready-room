import Combine
import CoreGraphics
import Foundation

/// Shared coordinator for all 8 desktop pop-outs: places them in non-overlapping 2D lanes, adjusts widths
/// and heights when multiple are open, keeps existing ones stable when a new one opens, and flashes the
/// clicked source button red when no space remains.
@MainActor
final class PopoutCoordinator: ObservableObject {
    struct Entry {
        let id: PopoutID
        let side: PopoutSide
        var anchorY: CGFloat
        var preferredSize: CGSize
        var minSize: CGSize
        var anchorAlign: PopoutAnchorAlign = .center
        let applySlot: (PopoutSlot) -> Void
    }

    @Published private(set) var slots: [PopoutID: PopoutSlot] = [:]
    @Published private(set) var flashingID: PopoutID? = nil
    @Published private(set) var flashLit = false

    private(set) var leftColumnFrame = CGRect.zero
    private(set) var rightCommsFrame: CGRect? = nil
    private(set) var visibleFrame = CGRect.zero
    private(set) var scale: CGFloat = 1

    private var entries: [PopoutID: Entry] = [:]
    private var lanes: [PopoutID: Int] = [:]
    private var order: [PopoutID: Int] = [:]
    private var nextOrder = 1
    private var flashTimers: [DispatchWorkItem] = []

    /// Middle strip between the left column and the COMMS side panel (or the screen's right edge).
    var strip: CGRect {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else { return .zero }
        let minX = leftColumnFrame.width > 0 ? leftColumnFrame.maxX : visibleFrame.minX
        let maxX = rightCommsFrame.map(\.minX) ?? visibleFrame.maxX
        return CGRect(x: minX, y: visibleFrame.minY, width: max(0, maxX - minX), height: visibleFrame.height)
    }

    /// Updates the surrounding column/panel bounds and re-layouts all currently open pop-outs.
    func updateStrip(leftColumn: CGRect, rightComms: CGRect?, visible: CGRect, scale: CGFloat) {
        let unchanged = leftColumnFrame == leftColumn && rightCommsFrame == rightComms
            && visibleFrame == visible && abs(self.scale - scale) < 0.001
        guard !unchanged else { return }
        leftColumnFrame = leftColumn
        rightCommsFrame = rightComms
        visibleFrame = visible
        self.scale = scale
        guard !entries.isEmpty else { return }
        _ = relayout()
    }

    /// Registers or updates an open pop-out. Returns its assigned slot, or `nil` (after flashing its button
    /// red) if adding or resizing it cannot fit alongside already-open pop-outs.
    @discardableResult
    func openOrUpdate(_ entry: Entry) -> PopoutSlot? {
        let wasOpen = entries[entry.id] != nil
        let oldEntry = entries[entry.id]
        let oldLane = lanes[entry.id]
        let oldOrder = order[entry.id]

        if !wasOpen {
            order[entry.id] = nextOrder
            nextOrder += 1
        }
        entries[entry.id] = entry

        if let slot = relayout(target: entry.id) {
            return slot
        }

        // Refused: restore previous state untouched and flash the trigger button red.
        if let oldEntry {
            entries[entry.id] = oldEntry
            lanes[entry.id] = oldLane
            order[entry.id] = oldOrder
        } else {
            entries.removeValue(forKey: entry.id)
            lanes.removeValue(forKey: entry.id)
            order.removeValue(forKey: entry.id)
        }
        triggerOverflowFlash(entry.id)
        return nil
    }

    /// Removes a closed pop-out and lets remaining pop-outs slide inward and re-expand.
    func close(_ id: PopoutID) {
        guard entries.removeValue(forKey: id) != nil else { return }
        lanes.removeValue(forKey: id)
        order.removeValue(forKey: id)
        slots.removeValue(forKey: id)
        guard !entries.isEmpty else { return }
        _ = relayout()
    }

    /// Runs three red alert pulses on the trigger button for `id` without moving open pop-outs.
    func triggerOverflowFlash(_ id: PopoutID) {
        cancelFlashTimers()
        flashingID = id
        flashLit = true
        let steps: [(TimeInterval, Bool, Bool)] = [
            (0.11, false, false),
            (0.22, true, false),
            (0.33, false, false),
            (0.44, true, false),
            (0.56, false, true),
        ]
        for (delay, lit, finish) in steps {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.flashLit = lit
                    if finish { self.flashingID = nil }
                }
            }
            flashTimers.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func isFlashing(_ id: PopoutID) -> Bool { flashingID == id && flashLit }

    func connector(for id: PopoutID) -> PopoutConnector? { slots[id]?.connector }

    /// Test helper: installs a strip and slot snapshot directly (e.g. offline multi-popout renders).
    func stage(slots: [PopoutID: PopoutSlot], flashingID: PopoutID? = nil, flashLit: Bool = false) {
        self.slots = slots
        self.flashingID = flashingID
        self.flashLit = flashLit
    }

    @discardableResult
    private func relayout(target: PopoutID? = nil) -> PopoutSlot? {
        let currentStrip = strip
        guard currentStrip.width > 0, currentStrip.height > 0 else { return nil }
        let specs = entries.values.map { entry in
            PopoutSpec(
                id: entry.id,
                side: entry.side,
                anchorY: entry.anchorY,
                preferredSize: entry.preferredSize,
                minSize: entry.minSize,
                anchorAlign: entry.anchorAlign,
                preferredLane: lanes[entry.id],
                order: order[entry.id] ?? 0
            )
        }
        let result = PopoutLayout.solve(requests: specs, strip: currentStrip, scale: scale)
        guard result.accepted else { return nil }
        slots = result.slots
        for (id, slot) in result.slots {
            lanes[id] = slot.lane
        }
        for (id, slot) in result.slots {
            entries[id]?.applySlot(slot)
        }
        return target.flatMap { result.slots[$0] }
    }

    private func cancelFlashTimers() {
        for timer in flashTimers { timer.cancel() }
        flashTimers.removeAll()
    }
}
