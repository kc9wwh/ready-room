import SwiftUI

/// The COMMS side panel's DIAG section: CPU, memory, disk, battery, network throughput/Wi-Fi, and Bluetooth devices.
struct CommsDiagSection: View {
    let theme: Theme
    @ObservedObject var specs: SystemSpecsModel
    let config: SystemSpecsConfig
    let rail: CGFloat

    var body: some View {
        let s = specs.snapshot
        RSection(theme: theme, railWidth: rail, railHex: theme.hexValue("railCore"), code: "DIAG",
                 railCode: SystemSpecsLogic.diagRailCode(snapshot: s)) {
            ViewThatFits(in: .vertical) {
                fullBody(s)
                compactBody(s)
            }
        }
    }

    private func fullBody(_ s: SystemSpecsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            DiagComputeGrid(theme: theme, snapshot: s, rowSpacing: 4)
            if let net = s.network {
                hairline
                DiagNetworkRow(theme: theme, net: net, config: config, specs: specs)
            }
            if config.bluetooth, !s.bluetooth.isEmpty {
                hairline
                DiagBluetoothList(theme: theme, devices: s.bluetooth)
            }
        }
    }

    private func compactBody(_ s: SystemSpecsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            DiagComputeGrid(theme: theme, snapshot: s, rowSpacing: 3)
            if let net = s.network {
                hairline
                DiagCompactNetworkRow(theme: theme, net: net, config: config, specs: specs)
            }
            if config.bluetooth, !s.bluetooth.isEmpty {
                DiagCompactBluetoothRow(theme: theme, devices: s.bluetooth)
            }
        }
    }

    private var hairline: some View {
        Rectangle().fill(theme("lineDim").opacity(0.75)).frame(height: 1)
    }
}

private struct DiagComputeGrid: View {
    let theme: Theme
    let snapshot: SystemSpecsSnapshot
    var rowSpacing: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            HStack(spacing: 11) {
                cpuBox
                memBox
            }
            HStack(spacing: 11) {
                diskBox
                if let batt = snapshot.battery {
                    battBox(batt)
                }
            }
        }
    }

    @ViewBuilder
    private var cpuBox: some View {
        if let cpu = snapshot.cpu {
            DiagMeterBox(
                theme: theme,
                label: "CPU",
                detail: "\(cpu.cores)C",
                valueText: "\(Int(cpu.usagePercent.rounded()))%",
                percent: cpu.usagePercent,
                role: SystemSpecsLogic.usageRole(percent: cpu.usagePercent)
            )
        } else {
            DiagMeterBox(theme: theme, label: "CPU", detail: "", valueText: "–", percent: 0, role: "dim")
        }
    }

    @ViewBuilder
    private var memBox: some View {
        if let mem = snapshot.memory {
            let pct = mem.percent
            DiagMeterBox(
                theme: theme,
                label: "MEM",
                detail: SystemSpecsLogic.formatMemoryDetail(mem),
                valueText: "\(Int(pct.rounded()))%",
                percent: pct,
                role: SystemSpecsLogic.usageRole(percent: pct)
            )
        } else {
            DiagMeterBox(theme: theme, label: "MEM", detail: "", valueText: "–", percent: 0, role: "dim")
        }
    }

    @ViewBuilder
    private var diskBox: some View {
        if let disk = snapshot.disk {
            let pct = disk.usedPercent
            let detail = snapshot.battery == nil
                ? SystemSpecsLogic.formatDiskFullDetail(disk)
                : SystemSpecsLogic.formatDiskFree(disk)
            DiagMeterBox(
                theme: theme,
                label: "DISK",
                detail: detail,
                valueText: "\(Int(pct.rounded()))%",
                percent: pct,
                role: SystemSpecsLogic.diskRole(usedPercent: pct)
            )
        } else {
            DiagMeterBox(theme: theme, label: "DISK", detail: "", valueText: "–", percent: 0, role: "dim")
        }
    }

    private func battBox(_ batt: BatterySample) -> some View {
        DiagMeterBox(
            theme: theme,
            label: "BATT",
            detail: SystemSpecsLogic.formatBatteryDetail(batt),
            valueText: "\(batt.percent)%",
            percent: Double(batt.percent),
            role: SystemSpecsLogic.batteryRole(batt)
        )
    }
}

private struct DiagMeterBox: View {
    let theme: Theme
    let label: String
    let detail: String
    let valueText: String
    let percent: Double
    let role: String

    var body: some View {
        let color = theme(role)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label)
                    .font(lfont(11)).tracking(0.8).foregroundColor(theme("labelHi")).lineLimit(1).fixedSize()
                if !detail.isEmpty {
                    Text(detail)
                        .font(lfont(9.5)).tracking(0.4).foregroundColor(theme("dim"))
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 2)
                Text(valueText)
                    .font(lfont(15)).foregroundColor(color).lineLimit(1).fixedSize()
            }
            Meter(percent: percent, color: color, off: theme("dim").opacity(0.28), segments: 10, height: 6)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DiagNetworkRow: View {
    let theme: Theme
    let net: NetworkSample
    let config: SystemSpecsConfig
    let specs: SystemSpecsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            topLine
            if net.kind != .offline || net.needsLocationGrant(config: config) || config.speedTest {
                bottomLine
            }
        }
    }

    private var topLine: some View {
        HStack(spacing: 6) {
            DiagPill(theme: theme, label: net.kindTitle, role: net.kindRole, lit: net.kind != .offline)
                .fixedSize()
            Text(net.displayName)
                .font(lfont(13)).tracking(0.6)
                .foregroundColor(net.ssid != nil ? theme("numeral") : theme("labelHi"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if net.kind == .wifi {
                DiagSignalBars(theme: theme, bars: SystemSpecsLogic.signalBars(rssi: net.rssi))
                if let phy = net.phySummary {
                    Text(phy)
                        .font(lfont(10)).tracking(0.5).foregroundColor(theme("dim"))
                        .lineLimit(1).fixedSize()
                }
            }
        }
    }

    private var bottomLine: some View {
        let dn = SystemSpecsLogic.formatRate(net.downBytesPerSec)
        let up = SystemSpecsLogic.formatRate(net.upBytesPerSec)
        return HStack(spacing: 10) {
            if net.kind != .offline {
                rateReadout(arrow: "▼", color: theme("info"), value: dn.value, unit: dn.unit)
                rateReadout(arrow: "▲", color: theme("accent"), value: up.value, unit: up.unit)
            }
            Spacer(minLength: 4)
            DiagNetworkActionPill(theme: theme, net: net, config: config, specs: specs)
        }
    }

    private func rateReadout(arrow: String, color: Color, value: String, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(arrow).font(.system(size: 8, weight: .bold)).foregroundColor(color)
            Text(value).font(lfont(11.5)).tracking(0.4).foregroundColor(theme("text")).lineLimit(1)
            Text(unit).font(lfont(9.5)).tracking(0.4).foregroundColor(theme("dim")).lineLimit(1)
        }
        .fixedSize()
    }
}

private struct DiagCompactNetworkRow: View {
    let theme: Theme
    let net: NetworkSample
    let config: SystemSpecsConfig
    let specs: SystemSpecsModel

    var body: some View {
        let dn = SystemSpecsLogic.formatRate(net.downBytesPerSec)
        let up = SystemSpecsLogic.formatRate(net.upBytesPerSec)
        HStack(spacing: 5) {
            DiagPill(theme: theme, label: net.kindTitle, role: net.kindRole, lit: net.kind != .offline)
                .fixedSize()
            Text(net.displayName)
                .font(lfont(12)).tracking(0.5)
                .foregroundColor(net.ssid != nil ? theme("numeral") : theme("labelHi"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if net.kind != .offline {
                compactRates(dn: dn, up: up)
            }
            DiagNetworkActionPill(theme: theme, net: net, config: config, specs: specs)
        }
    }

    private func compactRates(dn: (value: String, unit: String), up: (value: String, unit: String)) -> some View {
        HStack(spacing: 5) {
            compactRate("▼", theme("info"), dn.value, String(dn.unit.prefix(1)))
            compactRate("▲", theme("accent"), up.value, String(up.unit.prefix(1)))
        }
        .fixedSize()
    }

    private func compactRate(_ arrow: String, _ color: Color, _ val: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1.5) {
            Text(arrow).font(.system(size: 7.5, weight: .bold)).foregroundColor(color)
            Text("\(val)\(unit)").font(lfont(10.5)).tracking(0.3).foregroundColor(theme("text")).lineLimit(1)
        }
    }
}

private struct DiagNetworkActionPill: View {
    let theme: Theme
    let net: NetworkSample
    let config: SystemSpecsConfig
    let specs: SystemSpecsModel

    var body: some View {
        if net.needsLocationGrant(config: config) {
            DiagPill(theme: theme, label: "GRANT LOC", role: "warn") {
                specs.requestLocationAccess()
            }
            .fixedSize()
            .help(net.locationDenied
                  ? "Open Location Services in System Settings to show Wi-Fi SSID"
                  : "Allow Location Services to show Wi-Fi SSID")
        } else if config.speedTest, net.kind != .offline {
            let running: Bool = { if case .running = specs.speedTest { return true }; return false }()
            let failed: Bool = { if case .failed = specs.speedTest { return true }; return false }()
            let role = running ? "info" : failed ? "warn" : "pillNext"
            DiagPill(theme: theme, label: SystemSpecsLogic.speedTestLabel(specs.speedTest),
                     role: role, lit: running || failed) {
                specs.toggleSpeedTest()
            }
            .fixedSize()
            .help(running ? "Speed test running · click to cancel" : "Run macOS networkQuality speed test")
        }
    }
}

private extension NetworkSample {
    func needsLocationGrant(config: SystemSpecsConfig) -> Bool {
        kind == .wifi && config.wifiSSID && ssid == nil && !locationAuthorized
    }

    var kindTitle: String {
        switch kind {
        case .wifi: return "WI-FI"
        case .ethernet: return "ETH"
        case .offline: return "OFFLINE"
        }
    }

    var kindRole: String {
        switch kind {
        case .wifi:
            return SystemSpecsLogic.signalBars(rssi: rssi) <= 1 ? "warn" : "pillNext"
        case .ethernet: return "pillNext"
        case .offline: return "pillAllDay"
        }
    }

    var displayName: String {
        if let ssid, !ssid.isEmpty { return ssid.uppercased() }
        if let bandLabel, !bandLabel.isEmpty { return bandLabel }
        return interfaceName.isEmpty ? "NO LINK" : interfaceName.uppercased()
    }

    var phySummary: String? {
        var parts: [String] = []
        if let tx = txRateMbps, tx > 0 { parts.append("\(Int(tx.rounded()))M") }
        if let rssi { parts.append("\(rssi)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct DiagSignalBars: View {
    let theme: Theme
    let bars: Int

    var body: some View {
        let onColor = bars <= 1 ? theme("warn") : theme("info")
        let offColor = theme("dim").opacity(0.28)
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 0.75)
                    .fill(i < bars ? onColor : offColor)
                    .frame(width: 2.5, height: CGFloat(4 + i * 2))
            }
        }
        .frame(height: 10, alignment: .bottom)
    }
}

private struct DiagBluetoothList: View {
    let theme: Theme
    let devices: [BluetoothDevice]

    var body: some View {
        let shown = Array(devices.prefix(3))
        VStack(alignment: .leading, spacing: 3) {
            ForEach(shown) { dev in
                DiagBluetoothRow(theme: theme, device: dev)
            }
            if devices.count > 3 {
                Text("+\(devices.count - 3) MORE CONNECTED")
                    .font(lfont(9.5)).tracking(0.6).foregroundColor(theme("dim")).lineLimit(1)
            }
        }
    }
}

private struct DiagCompactBluetoothRow: View {
    let theme: Theme
    let devices: [BluetoothDevice]

    var body: some View {
        HStack(spacing: 5) {
            Text("BT")
                .font(lfont(9.5, 700)).tracking(0.6).lineLimit(1)
                .padding(.horizontal, 6)
                .frame(height: 15)
                .lcarsFill(theme, theme.hexValue("pillAllDay"), lit: !theme.outline, Capsule(style: .continuous))
                .fixedSize()
            Text(SystemSpecsLogic.compactBluetoothSummary(devices))
                .font(lfont(10.5)).tracking(0.4).foregroundColor(theme("labelHi"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DiagBluetoothRow: View {
    let theme: Theme
    let device: BluetoothDevice

    var body: some View {
        HStack(spacing: 6) {
            Text(device.kindLabel)
                .font(lfont(9.5, 700)).tracking(0.6).lineLimit(1)
                .padding(.horizontal, 6)
                .frame(height: 15)
                .lcarsFill(theme, theme.hexValue("pillAllDay"), lit: !theme.outline, Capsule(style: .continuous))
                .fixedSize()
            Text(device.name.uppercased())
                .font(lfont(11.5)).tracking(0.5).foregroundColor(theme("text"))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailingStatus
        }
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if device.hasPodsBattery {
            podsText
        } else if let pct = device.batteryPercent {
            let role = SystemSpecsLogic.bluetoothBatteryRole(pct)
            HStack(spacing: 5) {
                DiagMiniBar(percent: pct, color: theme(role), off: theme("dim").opacity(0.28))
                Text("\(pct)%")
                    .font(lfont(11)).tracking(0.4).foregroundColor(theme(role)).lineLimit(1)
                    .frame(minWidth: 24, alignment: .trailing)
            }
            .fixedSize()
        } else {
            Text("LINKED")
                .font(lfont(9.5)).tracking(0.6).foregroundColor(theme("info")).lineLimit(1).fixedSize()
        }
    }

    private var podsText: some View {
        var parts: [String] = []
        if let l = device.leftPercent { parts.append("L \(l)") }
        if let r = device.rightPercent { parts.append("R \(r)") }
        if let c = device.casePercent { parts.append("C \(c)") }
        return Text(parts.joined(separator: " · "))
            .font(lfont(10.5)).tracking(0.5).foregroundColor(theme("labelHi")).lineLimit(1).fixedSize()
    }
}

private struct DiagMiniBar: View {
    let percent: Int
    let color: Color
    let off: Color

    var body: some View {
        let segments = 5
        let on = max(1, Int((Double(max(0, min(100, percent))) / 100.0 * Double(segments)).rounded()))
        HStack(spacing: 1.5) {
            ForEach(0..<segments, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < on ? color : off)
            }
        }
        .frame(width: 30, height: 5)
    }
}

private struct DiagPill: View {
    let theme: Theme
    let label: String
    var role = "pill"
    var lit = true
    var action: (() -> Void)? = nil

    private var fill: String { theme.hexValue(lit ? role : "pillAllDay") }
    private var shape: Capsule { Capsule(style: .continuous) }

    var body: some View {
        if let action {
            Button(action: action) { content }
                .buttonStyle(PressDim())
        } else {
            content
        }
    }

    private var content: some View {
        Text(label.uppercased())
            .font(lfont(11, 700)).tracking(0.65).lineLimit(1)
            .padding(.horizontal, 7)
            .frame(height: 16)
            .lcarsFill(theme, fill, lit: lit, shape)
            .contentShape(shape)
    }
}
