import Foundation

enum KeychronChargingState: UInt8, Equatable {
    case notCharging = 0
    case charging = 1
    case fullCharged = 2
}

enum KeychronTransport: UInt8, Equatable {
    case none = 0
    case usb = 1
    case bluetooth = 2
    case wireless24G = 4
}

struct KeychronReceiverSlot: Equatable {
    let vid: UInt16
    let pid: UInt16
    let connected: Bool
}

struct KeychronBatteryReport: Equatable {
    let percent: Int
    let voltageMv: Int
    let chargingState: KeychronChargingState
    let transport: KeychronTransport
    let modelID: UInt8
}

enum KeychronPollOutcome: Equatable {
    case reading(BluetoothDevice)
    case connectedIdle(pid: UInt16)
    case connectedTimedOut(pid: UInt16)

    var deviceID: String {
        switch self {
        case .reading(let dev):
            return dev.id
        case .connectedIdle(let pid), .connectedTimedOut(let pid):
            return KeychronHID.deviceID(pid: pid)
        }
    }
}

/// Retains last-known wireless Keychron readings across idle polls and brief RF misses while evicting sleeping/unplugged boards immediately.
/// Also tracks per-device wireless query cooldowns so timeouts never trigger a 30-second wake loop.
struct KeychronHIDCache {
    private struct Entry {
        var device: BluetoothDevice?
        var missedPolls: Int
        var nextWirelessQueryAt: Date?
    }

    private var entries: [String: Entry] = [:]
    private var refreshInterval: TimeInterval = KeychronHID.defaultWirelessRefreshInterval

    var cachedIDs: Set<String> {
        Set(entries.compactMap { $0.value.device != nil ? $0.key : nil })
    }

    var nextWirelessQueryAtByID: [String: Date] {
        var out: [String: Date] = [:]
        for (id, entry) in entries {
            if let next = entry.nextWirelessQueryAt { out[id] = next }
        }
        return out
    }

    mutating func reset() {
        entries.removeAll()
    }

    mutating func setRefreshInterval(_ interval: TimeInterval) {
        refreshInterval = max(60, interval)
    }

    mutating func apply(_ outcomes: [KeychronPollOutcome], now: Date = Date()) -> [BluetoothDevice] {
        var order: [String] = []
        var bestByID: [String: KeychronPollOutcome] = [:]
        for outcome in outcomes {
            let id = outcome.deviceID
            if let current = bestByID[id] {
                bestByID[id] = preferredOutcome(current, outcome)
            } else {
                order.append(id)
                bestByID[id] = outcome
            }
        }

        let presentIDs = Set(order)
        entries = entries.filter { presentIDs.contains($0.key) }

        var resolved: [BluetoothDevice] = []
        resolved.reserveCapacity(order.count)
        for id in order {
            guard let outcome = bestByID[id] else { continue }
            switch outcome {
            case .reading(let dev):
                entries[id] = Entry(device: dev, missedPolls: 0, nextWirelessQueryAt: now.addingTimeInterval(refreshInterval))
                resolved.append(dev)
            case .connectedIdle:
                if let cached = entries[id]?.device {
                    resolved.append(cached)
                }
            case .connectedTimedOut:
                var entry = entries[id] ?? Entry(device: nil, missedPolls: 0, nextWirelessQueryAt: nil)
                entry.missedPolls += 1
                if let dev = entry.device, entry.missedPolls <= KeychronHID.maxTransientMisses {
                    entry.nextWirelessQueryAt = now.addingTimeInterval(backoffDelay(forMissCount: entry.missedPolls))
                    entries[id] = entry
                    resolved.append(dev)
                } else {
                    // Drop the stale reading but retain the cooldown so active typing doesn't retry every 30 s.
                    entry.device = nil
                    entry.nextWirelessQueryAt = now.addingTimeInterval(backoffDelay(forMissCount: entry.missedPolls))
                    entries[id] = entry
                }
            }
        }
        return resolved
    }

    private func backoffDelay(forMissCount count: Int) -> TimeInterval {
        let schedule = KeychronHID.wirelessTimeoutBackoffSeconds
        let index = min(max(count - 1, 0), schedule.count - 1)
        return min(refreshInterval, schedule[index])
    }

    private func preferredOutcome(_ lhs: KeychronPollOutcome, _ rhs: KeychronPollOutcome) -> KeychronPollOutcome {
        switch (lhs, rhs) {
        case (.reading(let lDev), .reading(let rDev)):
            return (!lDev.isCharging && rDev.isCharging) ? rhs : lhs
        case (.reading, _):
            return lhs
        case (_, .reading):
            return rhs
        case (.connectedIdle, _):
            return lhs
        case (_, .connectedIdle):
            return rhs
        default:
            return lhs
        }
    }
}

/// Pure parsing, naming, and peripheral-list merging for Keychron QMK Raw HID (`0xFF60 / 0x0061`).
enum KeychronHID {
    static let vendorID: UInt16 = 0x3434
    static let linkReceiverPID: UInt16 = 0xD030
    static let ultraLinkReceiverPID: UInt16 = 0xD028
    static let rawHIDUsagePage = 0xFF60
    static let rawHIDUsage = 0x0061
    static let reportLength = 32
    static let cmdReceiverState: UInt8 = 0xB2
    static let cmdGetBattery: UInt8 = 0xA4
    static let wirelessBatteryTimeoutSeconds: TimeInterval = 2.0
    static let wiredBatteryTimeoutSeconds: TimeInterval = 0.5
    static let activeIdleThresholdSeconds: TimeInterval = 35
    static let maxTransientMisses = 3
    static let defaultWirelessRefreshInterval: TimeInterval = 15 * 60
    static let wirelessTimeoutBackoffSeconds: [TimeInterval] = [5 * 60, 10 * 60, 15 * 60]

    static func deviceID(pid: UInt16) -> String {
        String(format: "keychron:%04x:%04x", vendorID, pid)
    }

    static func shouldQueryWirelessBattery(
        keyboardIdleSeconds: Double,
        now: Date,
        nextWirelessQueryAt: Date?
    ) -> Bool {
        // No prior query or cooldown (fresh launch, reconnect, or post-eviction): bootstrap one reading
        // even if the keyboard is idle so the device appears in DIAG immediately.
        guard let next = nextWirelessQueryAt else { return true }
        guard keyboardIdleSeconds.isFinite, keyboardIdleSeconds < activeIdleThresholdSeconds else { return false }
        return now >= next
    }

    static let knownModelNames: [UInt16: String] = [
        0x0810: "Q1 Max",
        0x0820: "Q2 Max",
        0x0830: "Q3 Max",
        0x0850: "Q5 Max",
        0x0860: "Q6 Max",
        0x08A0: "Q10 Max",
        0x08A1: "Q10 Max",
        0x0910: "V1 Max",
        0x0920: "V2 Max",
        0x0960: "V6 Max",
    ]

    static func parseReceiverState(_ report: [UInt8]) -> [KeychronReceiverSlot] {
        guard report.count >= 2, report[0] == cmdReceiverState else { return [] }
        let count = min(Int(report[1]), (report.count - 2) / 5)
        var slots: [KeychronReceiverSlot] = []
        slots.reserveCapacity(count)
        for i in 0..<count {
            let base = 2 + i * 5
            let vid = UInt16(report[base]) | (UInt16(report[base + 1]) << 8)
            let pid = UInt16(report[base + 2]) | (UInt16(report[base + 3]) << 8)
            let connected = report[base + 4] == 1
            slots.append(KeychronReceiverSlot(vid: vid, pid: pid, connected: connected))
        }
        return slots
    }

    static func parseBatteryReport(_ report: [UInt8]) -> KeychronBatteryReport? {
        guard report.count >= 7, report[0] == cmdGetBattery, report[1] <= 100 else { return nil }
        let percent = Int(report[1])
        let voltageMv = Int(report[2]) | (Int(report[3]) << 8)
        let chargingState = KeychronChargingState(rawValue: report[4]) ?? .notCharging
        let transport = KeychronTransport(rawValue: report[5]) ?? .none
        let modelID = report[6]
        return KeychronBatteryReport(
            percent: percent,
            voltageMv: voltageMv,
            chargingState: chargingState,
            transport: transport,
            modelID: modelID
        )
    }

    static func displayName(pid: UInt16, productName: String?, modelID: UInt8) -> String {
        if let known = knownModelNames[pid] {
            return known
        }
        if let raw = productName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           !raw.lowercased().contains("link") {
            let stripped: String
            if raw.lowercased().hasPrefix("keychron ") {
                stripped = String(raw.dropFirst("keychron ".count)).trimmingCharacters(in: .whitespaces)
            } else {
                stripped = raw
            }
            if !stripped.isEmpty {
                return stripped
            }
        }
        switch modelID {
        case 1: return "K10 HE"
        case 3: return "K2 HE"
        default: return "Keychron"
        }
    }

    static func makeDevice(pid: UInt16, productName: String?, report: KeychronBatteryReport) -> BluetoothDevice {
        BluetoothDevice(
            id: deviceID(pid: pid),
            name: displayName(pid: pid, productName: productName, modelID: report.modelID),
            kindLabel: "KBD",
            batteryPercent: report.percent,
            leftPercent: nil,
            rightPercent: nil,
            casePercent: nil,
            isCharging: report.chargingState == .charging,
            isWirelessHID: true
        )
    }

    /// Merges Bluetooth peripherals with Keychron 2.4 GHz / USB HID devices, deduping by ID and normalized name.
    static func merge(bluetooth: [BluetoothDevice], keychron: [BluetoothDevice]) -> [BluetoothDevice] {
        var dedupedKC: [BluetoothDevice] = []
        var kcIndexByID: [String: Int] = [:]
        for dev in keychron {
            if let existing = kcIndexByID[dev.id] {
                if !dedupedKC[existing].isCharging && dev.isCharging {
                    dedupedKC[existing] = dev
                }
            } else {
                kcIndexByID[dev.id] = dedupedKC.count
                dedupedKC.append(dev)
            }
        }

        var consumedKCIndices = Set<Int>()
        var merged: [BluetoothDevice] = []
        merged.reserveCapacity(bluetooth.count + dedupedKC.count)

        for bt in bluetooth {
            let normBT = normalizeDeviceName(bt.name)
            if let kcIdx = dedupedKC.indices.first(where: {
                !consumedKCIndices.contains($0) && normalizeDeviceName(dedupedKC[$0].name) == normBT
            }) {
                consumedKCIndices.insert(kcIdx)
                let btHasBattery = bt.batteryPercent != nil || bt.hasPodsBattery
                merged.append(btHasBattery ? bt : dedupedKC[kcIdx])
            } else {
                merged.append(bt)
            }
        }

        for (idx, kc) in dedupedKC.enumerated() where !consumedKCIndices.contains(idx) {
            merged.append(kc)
        }

        let withBattery = merged.filter { $0.batteryPercent != nil || $0.hasPodsBattery }
        let withoutBattery = merged.filter { $0.batteryPercent == nil && !$0.hasPodsBattery }
        return withBattery + withoutBattery
    }

    private static func normalizeDeviceName(_ name: String) -> String {
        var s = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .lowercased()
        if s.hasPrefix("keychron ") {
            s = String(s.dropFirst("keychron ".count)).trimmingCharacters(in: .whitespaces)
        }
        let suffixes = [" knob", " ansi", " iso"]
        var trimmed = true
        while trimmed {
            trimmed = false
            for suffix in suffixes where s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                trimmed = true
            }
        }
        return s
    }
}
