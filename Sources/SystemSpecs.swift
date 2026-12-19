import Foundation

/// Settings for the COMMS side panel's DIAG telemetry section (`"specs"` in config.json).
struct SystemSpecsConfig: Equatable {
    static let defaultKeychronRefreshMinutes = 15
    static let keychronRefreshMinutesRange = 1...120

    var enabled = true
    var bluetooth = true
    var keychron = true
    var keychronRefreshMinutes = defaultKeychronRefreshMinutes
    var wifiSSID = true
    var speedTest = true

    init() {}

    init(json d: [String: Any]) {
        enabled = (d["enabled"] as? Bool) ?? enabled
        bluetooth = (d["bluetooth"] as? Bool) ?? bluetooth
        keychron = (d["keychron"] as? Bool) ?? keychron
        if let raw = num(d["keychronRefreshMinutes"]) {
            keychronRefreshMinutes = Self.clampKeychronRefreshMinutes(Int(raw.rounded()))
        }
        wifiSSID = (d["wifiSSID"] as? Bool) ?? wifiSSID
        speedTest = (d["speedTest"] as? Bool) ?? speedTest
    }

    static func clampKeychronRefreshMinutes(_ value: Int) -> Int {
        min(keychronRefreshMinutesRange.upperBound, max(keychronRefreshMinutesRange.lowerBound, value))
    }
}

/// Tracks display, screen-lock, session, and system sleep state so DIAG telemetry stops polling while the Mac is asleep or locked.
struct SystemSpecsPowerGate: Equatable {
    private var displayAsleep = false
    private var screenLocked = false
    private var sessionInactive = false
    private var systemAsleep = false

    var shouldCollect: Bool {
        !displayAsleep && !screenLocked && !sessionInactive && !systemAsleep
    }

    mutating func displayDidSleep() { displayAsleep = true }
    mutating func displayDidWake() { displayAsleep = false }
    mutating func screenDidLock() { screenLocked = true }
    mutating func screenDidUnlock() { screenLocked = false }
    mutating func sessionDidResignActive() { sessionInactive = true }
    mutating func sessionDidBecomeActive() { sessionInactive = false }
    mutating func systemWillSleep() { systemAsleep = true }
    mutating func systemDidWake() { systemAsleep = false }
}

/// Raw Mach CPU tick totals across all cores.
struct CPUTicks: Equatable {
    let active: UInt64
    let idle: UInt64
}

struct CPUSample: Equatable {
    let usagePercent: Double
    let cores: Int
}

struct MemorySample: Equatable {
    let usedBytes: UInt64
    let totalBytes: UInt64

    var percent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, Double(usedBytes) / Double(totalBytes) * 100))
    }
}

struct DiskSample: Equatable {
    let availableBytes: UInt64
    let totalBytes: UInt64

    var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        let used = totalBytes > availableBytes ? totalBytes - availableBytes : 0
        return min(100, max(0, Double(used) / Double(totalBytes) * 100))
    }
}

struct BatterySample: Equatable {
    let percent: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let isCharged: Bool
    let timeRemainingMinutes: Int?
    let watts: Int?
}

enum NetworkKind: Equatable {
    case wifi
    case ethernet
    case offline
}

struct NetworkSample: Equatable {
    let kind: NetworkKind
    let interfaceName: String
    let ssid: String?
    let bandLabel: String?
    let rssi: Int?
    let txRateMbps: Double?
    let downBytesPerSec: Double
    let upBytesPerSec: Double
    let locationAuthorized: Bool
    let locationDenied: Bool
}

struct BluetoothDevice: Equatable, Identifiable {
    let id: String
    let name: String
    let kindLabel: String
    let batteryPercent: Int?
    let leftPercent: Int?
    let rightPercent: Int?
    let casePercent: Int?
    var isCharging: Bool = false
    var isWirelessHID: Bool = false

    var hasPodsBattery: Bool {
        leftPercent != nil || rightPercent != nil || casePercent != nil
    }
}

enum SpeedTestState: Equatable {
    case idle
    case running
    case result(downMbps: Double, upMbps: Double, rttMs: Double?)
    case failed(String)
}

struct SystemSpecsSnapshot: Equatable {
    var cpu: CPUSample?
    var memory: MemorySample?
    var disk: DiskSample?
    var battery: BatterySample?
    var network: NetworkSample?
    var bluetooth: [BluetoothDevice] = []

    static let empty = SystemSpecsSnapshot()

    static let demo = SystemSpecsSnapshot(
        cpu: CPUSample(usagePercent: 18, cores: 14),
        memory: MemorySample(usedBytes: 32_749_125_632, totalBytes: 51_539_607_552),
        disk: DiskSample(availableBytes: 110_100_000_000, totalBytes: 494_400_000_000),
        battery: BatterySample(percent: 80, isCharging: false, isPluggedIn: true, isCharged: false, timeRemainingMinutes: nil, watts: 65),
        network: NetworkSample(
            kind: .wifi,
            interfaceName: "en0",
            ssid: "STARFLEET-6E",
            bandLabel: "WI-FI 6E · 6 GHZ",
            rssi: -68,
            txRateMbps: 432,
            downBytesPerSec: 14.2 * 1_048_576,
            upBytesPerSec: 1.8 * 1_048_576,
            locationAuthorized: true,
            locationDenied: false
        ),
        bluetooth: [
            BluetoothDevice(id: "DE:18:5C:F7:4E:C8", name: "MX Master 4", kindLabel: "MOUSE",
                            batteryPercent: 70, leftPercent: nil, rightPercent: nil, casePercent: nil),
            BluetoothDevice(id: "44:10:9A:21:8B:02", name: "AirPods Pro", kindLabel: "AUDIO",
                            batteryPercent: nil, leftPercent: 92, rightPercent: 88, casePercent: 64),
            BluetoothDevice(id: "keychron:3434:08a0", name: "Q10 Max", kindLabel: "KBD",
                            batteryPercent: 100, leftPercent: nil, rightPercent: nil, casePercent: nil,
                            isCharging: false, isWirelessHID: true),
        ]
    )
}

/// Pure telemetry calculations, threshold roles, formatting, and subprocess parsers.
enum SystemSpecsLogic {
    private static let gib = 1_073_741_824.0
    private static let decimalGB = 1_000_000_000.0

    static func cpuUsage(previous: CPUTicks, current: CPUTicks) -> Double {
        guard current.active >= previous.active, current.idle >= previous.idle else { return 0 }
        let dActive = Double(current.active - previous.active)
        let dIdle = Double(current.idle - previous.idle)
        let total = dActive + dIdle
        guard total > 0 else { return 0 }
        return min(100, max(0, dActive / total * 100))
    }

    static func memoryUsedBytes(internalPages: UInt64, purgeablePages: UInt64,
                                wiredPages: UInt64, compressedPages: UInt64, pageSize: UInt64) -> UInt64 {
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        return (appPages + wiredPages + compressedPages) * pageSize
    }

    static func byteRate(previous: UInt64, current: UInt64, elapsed: TimeInterval) -> Double {
        guard elapsed > 0.05, current >= previous else { return 0 }
        return Double(current - previous) / elapsed
    }

    static func formatRate(_ bytesPerSec: Double) -> (value: String, unit: String) {
        guard bytesPerSec.isFinite, bytesPerSec >= 0 else { return ("0", "KB/S") }
        let kb = bytesPerSec / 1024.0
        if kb < 1000.0 {
            return (String(Int(kb.rounded())), "KB/S")
        }
        let mb = bytesPerSec / 1_048_576.0
        if mb < 1000.0 {
            if mb < 100.0 {
                return (String(format: "%.1f", mb), "MB/S")
            }
            return (String(Int(mb.rounded())), "MB/S")
        }
        let gb = bytesPerSec / gib
        return (String(format: "%.1f", gb), "GB/S")
    }

    static func formatMemoryDetail(_ m: MemorySample) -> String {
        let usedGiB = Double(m.usedBytes) / gib
        let totalGiB = Double(m.totalBytes) / gib
        return String(format: "%.1f/%.0fG", usedGiB, totalGiB)
    }

    static func formatDiskFree(_ d: DiskSample) -> String {
        let gb = Double(d.availableBytes) / decimalGB
        if gb >= 1000.0 {
            return String(format: "%.1fT FREE", gb / 1000.0)
        }
        if gb >= 1.0 {
            return "\(Int(gb.rounded()))G FREE"
        }
        let mb = Double(d.availableBytes) / 1_000_000.0
        return "\(Int(mb.rounded()))M FREE"
    }

    static func formatDiskFullDetail(_ d: DiskSample) -> String {
        let free = formatDiskFree(d)
        let totalGB = Double(d.totalBytes) / decimalGB
        let totalText = totalGB >= 1000.0
            ? String(format: "%.1fT", totalGB / 1000.0)
            : "\(Int(totalGB.rounded()))G"
        return "\(free) / \(totalText)"
    }

    static func formatBatteryDetail(_ b: BatterySample) -> String {
        if b.isCharging {
            if let mins = b.timeRemainingMinutes, mins > 0 {
                return "CHG \(formatHM(mins))"
            }
            if let w = b.watts, w > 0 {
                return "CHG \(w)W"
            }
            return "CHARGING"
        }
        if b.isPluggedIn {
            if b.isCharged || b.percent >= 99 {
                return b.watts.map { "AC · \($0)W" } ?? "AC · FULL"
            }
            return "AC · HOLD"
        }
        if let mins = b.timeRemainingMinutes, mins > 0 {
            return formatHM(mins)
        }
        return "ON BATT"
    }

    static func formatHM(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return "\(m)M" }
        return "\(m / 60)H \(p2(m % 60))M"
    }

    static func signalBars(rssi: Int?) -> Int {
        guard let rssi else { return 0 }
        if rssi >= -55 { return 4 }
        if rssi >= -67 { return 3 }
        if rssi >= -76 { return 2 }
        if rssi >= -86 { return 1 }
        return 0
    }

    static func usageRole(percent: Double) -> String {
        percent >= 90 ? "alert" : percent >= 70 ? "warn" : "meterOk"
    }

    static func diskRole(usedPercent: Double) -> String {
        usedPercent >= 95 ? "alert" : usedPercent >= 85 ? "warn" : "meterOk"
    }

    static func batteryRole(_ b: BatterySample) -> String {
        if b.isPluggedIn { return "info" }
        if b.percent <= 10 { return "alert" }
        if b.percent <= 20 { return "warn" }
        return "meterOk"
    }

    static func bluetoothBatteryRole(_ pct: Int) -> String {
        pct <= 15 ? "alert" : pct <= 25 ? "warn" : "meterOk"
    }

    static func diagRailCode(snapshot: SystemSpecsSnapshot) -> String {
        if let cpu = snapshot.cpu, usageRole(percent: cpu.usagePercent) != "meterOk" { return "11-WARN" }
        if let mem = snapshot.memory, usageRole(percent: mem.percent) != "meterOk" { return "11-WARN" }
        if let disk = snapshot.disk, diskRole(usedPercent: disk.usedPercent) != "meterOk" { return "11-WARN" }
        if let batt = snapshot.battery {
            let role = batteryRole(batt)
            if role == "warn" || role == "alert" { return "11-WARN" }
        }
        if let mem = snapshot.memory, mem.totalBytes > 0 {
            let gb = Int((Double(mem.totalBytes) / gib).rounded())
            return String(format: "11-%03dG", min(999, max(0, gb)))
        }
        return "11-SPEC"
    }

    static func speedTestLabel(_ state: SpeedTestState) -> String {
        switch state {
        case .idle: return "TEST"
        case .running: return "TESTING…"
        case .result(let dn, let up, _): return "\(Int(dn.rounded()))↓ \(Int(up.rounded()))↑"
        case .failed: return "RETRY"
        }
    }

    static func compactBluetoothSummary(_ devices: [BluetoothDevice]) -> String {
        devices.prefix(3).map { dev in
            let name = dev.name.uppercased()
            if dev.hasPodsBattery {
                if let l = dev.leftPercent, let r = dev.rightPercent {
                    return "\(name) \(l)/\(r)"
                }
                if let l = dev.leftPercent { return "\(name) L\(l)" }
                if let r = dev.rightPercent { return "\(name) R\(r)" }
                if let c = dev.casePercent { return "\(name) C\(c)" }
            }
            if let pct = dev.batteryPercent {
                return dev.isCharging ? "\(name) CHG \(pct)%" : "\(name) \(pct)%"
            }
            return name
        }.joined(separator: " · ")
    }

    /// Combines `system_profiler SPBluetoothDataType -json` with `pmset -g accps` accessory percentages.
    static func parseBluetooth(profilerJSON: Data?, accpsText: String?) -> [BluetoothDevice] {
        let accps = parseAccps(accpsText)
        guard let root = parseJSON(profilerJSON) as? [String: Any] else { return [] }
        var devices: [BluetoothDevice] = []
        var seen = Set<String>()

        for entry in arr(root["SPBluetoothDataType"]) {
            let section = dict(entry)
            for item in arr(section["device_connected"]) {
                guard let map = item as? [String: Any] else { continue }
                for (name, rawProps) in map {
                    let props = dict(rawProps)
                    let address = str(props["device_address"])?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let id = (address?.isEmpty == false ? address! : normalizeName(name))
                    guard seen.insert(id).inserted else { continue }

                    let minor = str(props["device_minorType"]) ?? ""
                    let kind = bluetoothKindLabel(minorType: minor, name: name)
                    let left = parsePercent(props["device_batteryLevelLeft"])
                    let right = parsePercent(props["device_batteryLevelRight"])
                    let box = parsePercent(props["device_batteryLevelCase"])
                    var main = parsePercent(props["device_batteryLevelMain"])
                    let hasPods = left != nil || right != nil || box != nil
                    if main == nil, !hasPods {
                        main = accps[normalizeName(name)]
                    }

                    devices.append(BluetoothDevice(
                        id: id,
                        name: name,
                        kindLabel: kind,
                        batteryPercent: main,
                        leftPercent: left,
                        rightPercent: right,
                        casePercent: box
                    ))
                }
            }
        }

        let withBattery = devices.filter { $0.batteryPercent != nil || $0.hasPodsBattery }
        let withoutBattery = devices.filter { $0.batteryPercent == nil && !$0.hasPodsBattery }
        return withBattery + withoutBattery
    }

    static func parseNetworkQuality(json: Data) -> (downMbps: Double, upMbps: Double, rttMs: Double?)? {
        guard let root = parseJSON(json) as? [String: Any] else { return nil }
        let dl = num(root["dl_throughput"]) ?? 0
        let ul = num(root["ul_throughput"]) ?? 0
        guard dl.isFinite, ul.isFinite, dl > 0 || ul > 0 else { return nil }
        let rtt = num(root["base_rtt"]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        return (downMbps: dl / 1_000_000.0, upMbps: ul / 1_000_000.0, rttMs: rtt)
    }

    private static func parseAccps(_ text: String?) -> [String: Int] {
        guard let text, !text.isEmpty else { return [:] }
        var out: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let s = String(line)
            let groups = allMatches("^\\s*-(.+?)\\s+\\(id=\\d+\\)\\s+(\\d+)%", in: s)
            guard let m = groups.first, m.count >= 3 else { continue }
            let rawName = m[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if rawName.lowercased().hasPrefix("internalbattery") { continue }
            if let pct = Int(m[2]) {
                out[normalizeName(rawName)] = min(100, max(0, pct))
            }
        }
        return out
    }

    private static func normalizeName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .lowercased()
    }

    private static func parsePercent(_ raw: Any?) -> Int? {
        guard let s = str(raw)?.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty, let d = Double(s), d.isFinite else { return nil }
        return min(100, max(0, Int(d.rounded())))
    }

    private static func bluetoothKindLabel(minorType: String, name: String) -> String {
        let m = minorType.lowercased()
        let n = name.lowercased()
        if m.contains("mouse") || m.contains("trackpad") || n.contains("mouse") || n.contains("trackpad") {
            return "MOUSE"
        }
        if m.contains("keyboard") || n.contains("keyboard") || n.contains("keychron") {
            return "KBD"
        }
        if m.contains("headset") || m.contains("headphone") || m.contains("speaker")
            || m.contains("earbud") || m.contains("airpod") || m.contains("audio")
            || n.contains("airpods") || n.contains("beats") || n.contains("shokz")
            || n.contains("openfit") || n.contains("wh-1000") || n.contains("headphone") {
            return "AUDIO"
        }
        if m.contains("gamepad") || m.contains("joystick") || n.contains("controller") || n.contains("gamepad") {
            return "PAD"
        }
        return "BT"
    }
}
