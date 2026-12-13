import Foundation

let systemSpecsTests: [(String, () throws -> Void)] = [
    ("testSystemSpecsCPUDelta", testSystemSpecsCPUDelta),
    ("testSystemSpecsMemoryUsed", testSystemSpecsMemoryUsed),
    ("testSystemSpecsByteRateAndFormatting", testSystemSpecsByteRateAndFormatting),
    ("testSystemSpecsDiskAndBatteryFormatting", testSystemSpecsDiskAndBatteryFormatting),
    ("testSystemSpecsThresholdsAndSignalBars", testSystemSpecsThresholdsAndSignalBars),
    ("testSystemSpecsDiagRailCode", testSystemSpecsDiagRailCode),
    ("testSystemSpecsParseBluetoothHybrid", testSystemSpecsParseBluetoothHybrid),
    ("testSystemSpecsParseNetworkQuality", testSystemSpecsParseNetworkQuality),
    ("testSystemSpecsConfigLoading", testSystemSpecsConfigLoading),
    ("testKeychronHIDParseReceiverState", testKeychronHIDParseReceiverState),
    ("testKeychronHIDParseBatteryReport", testKeychronHIDParseBatteryReport),
    ("testKeychronHIDNamingAndMerge", testKeychronHIDNamingAndMerge),
    ("testKeychronHIDCacheAndIdlePolicy", testKeychronHIDCacheAndIdlePolicy),
]

private typealias S = SystemSpecsLogic

func testSystemSpecsCPUDelta() {
    let t1 = CPUTicks(active: 1000, idle: 3000)
    let t2 = CPUTicks(active: 1200, idle: 3800)
    check(abs(S.cpuUsage(previous: t1, current: t2) - 20.0) < 0.001, "20% active")
    check(S.cpuUsage(previous: t1, current: t1) == 0, "zero delta")
    check(S.cpuUsage(previous: CPUTicks(active: 100, idle: 100), current: CPUTicks(active: 200, idle: 100)) == 100, "100% active")
    check(S.cpuUsage(previous: t2, current: t1) == 0, "underflow guard")
}

func testSystemSpecsMemoryUsed() {
    let page: UInt64 = 16384
    let used = S.memoryUsedBytes(internalPages: 1000, purgeablePages: 200, wiredPages: 300, compressedPages: 400, pageSize: page)
    check(used == (800 + 300 + 400) * page, "used bytes \(used)")
    let saturating = S.memoryUsedBytes(internalPages: 100, purgeablePages: 250, wiredPages: 50, compressedPages: 10, pageSize: page)
    check(saturating == (50 + 10) * page, "purgeable > internal saturates at 0")
}

func testSystemSpecsByteRateAndFormatting() {
    check(S.byteRate(previous: 1000, current: 3048, elapsed: 2.0) == 1024, "1 KB/s")
    check(S.byteRate(previous: 5000, current: 1000, elapsed: 2.0) == 0, "counter reset/underflow")
    check(S.byteRate(previous: 1000, current: 2000, elapsed: 0.01) == 0, "tiny elapsed guard")

    check(S.formatRate(0) == ("0", "KB/S"), "0")
    check(S.formatRate(420 * 1024) == ("420", "KB/S"), "420 KB/S")
    check(S.formatRate(14.2 * 1_048_576) == ("14.2", "MB/S"), "14.2 MB/S")
    check(S.formatRate(128 * 1_048_576) == ("128", "MB/S"), "128 MB/S")
    check(S.formatRate(1.2 * 1_073_741_824) == ("1.2", "GB/S"), "1.2 GB/S")
    check(S.formatRate(-5) == ("0", "KB/S"), "negative rate")
}

func testSystemSpecsDiskAndBatteryFormatting() {
    let mem = MemorySample(usedBytes: UInt64(30.5 * 1_073_741_824.0), totalBytes: 48 * 1_073_741_824)
    check(S.formatMemoryDetail(mem) == "30.5/48G", S.formatMemoryDetail(mem))

    let disk = DiskSample(availableBytes: 110_100_000_000, totalBytes: 494_400_000_000)
    check(S.formatDiskFree(disk) == "110G FREE", S.formatDiskFree(disk))
    let tbDisk = DiskSample(availableBytes: 1_200_000_000_000, totalBytes: 2_000_000_000_000)
    check(S.formatDiskFree(tbDisk) == "1.2T FREE", S.formatDiskFree(tbDisk))

    let acHold = BatterySample(percent: 80, isCharging: false, isPluggedIn: true, isCharged: false, timeRemainingMinutes: nil, watts: 65)
    check(S.formatBatteryDetail(acHold) == "AC · HOLD", S.formatBatteryDetail(acHold))
    let acFull = BatterySample(percent: 100, isCharging: false, isPluggedIn: true, isCharged: true, timeRemainingMinutes: nil, watts: 65)
    check(S.formatBatteryDetail(acFull) == "AC · 65W", S.formatBatteryDetail(acFull))
    let chg = BatterySample(percent: 45, isCharging: true, isPluggedIn: true, isCharged: false, timeRemainingMinutes: 42, watts: 65)
    check(S.formatBatteryDetail(chg) == "CHG 42M", S.formatBatteryDetail(chg))
    let onBatt = BatterySample(percent: 62, isCharging: false, isPluggedIn: false, isCharged: false, timeRemainingMinutes: 312, watts: nil)
    check(S.formatBatteryDetail(onBatt) == "5H 12M", S.formatBatteryDetail(onBatt))
}

func testSystemSpecsThresholdsAndSignalBars() {
    check(S.signalBars(rssi: nil) == 0, "nil rssi")
    check(S.signalBars(rssi: -50) == 4, "4 bars")
    check(S.signalBars(rssi: -65) == 3, "3 bars")
    check(S.signalBars(rssi: -72) == 2, "2 bars")
    check(S.signalBars(rssi: -82) == 1, "1 bar")
    check(S.signalBars(rssi: -92) == 0, "0 bars")

    check(S.usageRole(percent: 50) == "meterOk", "ok")
    check(S.usageRole(percent: 70) == "warn", "warn")
    check(S.usageRole(percent: 90) == "alert", "alert")

    check(S.diskRole(usedPercent: 80) == "meterOk", "disk ok")
    check(S.diskRole(usedPercent: 85) == "warn", "disk warn")
    check(S.diskRole(usedPercent: 95) == "alert", "disk alert")

    let acLow = BatterySample(percent: 8, isCharging: true, isPluggedIn: true, isCharged: false, timeRemainingMinutes: nil, watts: 65)
    check(S.batteryRole(acLow) == "info", "plugged in stays info")
    let warnBatt = BatterySample(percent: 18, isCharging: false, isPluggedIn: false, isCharged: false, timeRemainingMinutes: 65, watts: nil)
    check(S.batteryRole(warnBatt) == "warn", "low battery warn")
    let critBatt = BatterySample(percent: 9, isCharging: false, isPluggedIn: false, isCharged: false, timeRemainingMinutes: 25, watts: nil)
    check(S.batteryRole(critBatt) == "alert", "critical battery alert")

    check(S.bluetoothBatteryRole(70) == "meterOk", "bt ok")
    check(S.bluetoothBatteryRole(25) == "warn", "bt warn")
    check(S.bluetoothBatteryRole(15) == "alert", "bt alert")
}

func testSystemSpecsDiagRailCode() {
    let nominal = SystemSpecsSnapshot.demo
    check(S.diagRailCode(snapshot: nominal) == "11-048G", S.diagRailCode(snapshot: nominal))

    var highCPU = nominal
    highCPU.cpu = CPUSample(usagePercent: 85, cores: 14)
    check(S.diagRailCode(snapshot: highCPU) == "11-WARN", "warn CPU flips rail code")

    var lowBatt = nominal
    lowBatt.battery = BatterySample(percent: 12, isCharging: false, isPluggedIn: false, isCharged: false, timeRemainingMinutes: 30, watts: nil)
    check(S.diagRailCode(snapshot: lowBatt) == "11-WARN", "low battery flips rail code")

    check(S.diagRailCode(snapshot: .empty) == "11-SPEC", "empty snapshot")
}

func testSystemSpecsParseBluetoothHybrid() {
    let json = """
    {
      "SPBluetoothDataType" : [
        {
          "device_connected" : [
            {
              "MX Master 4" : {
                "device_address" : "DE:18:5C:F7:4E:C8",
                "device_minorType" : "Mouse"
              }
            },
            {
              "Pro Controller" : {
                "device_address" : "E4:17:D8:6B:EB:54",
                "device_minorType" : "Gamepad"
              }
            },
            {
              "Josh’s AirPods Pro" : {
                "device_address" : "44:10:9A:21:8B:02",
                "device_minorType" : "Headset",
                "device_batteryLevelLeft" : "92%",
                "device_batteryLevelRight" : "88%",
                "device_batteryLevelCase" : "64%"
              }
            }
          ]
        }
      ]
    }
    """.data(using: .utf8)!

    let accps = """
    Now drawing from 'AC Power'
     -InternalBattery-0 (id=23855203)\t80%; AC attached; not charging present: true
     -MX Master 4 (id=45618059)\t70%;
    """

    let devices = S.parseBluetooth(profilerJSON: json, accpsText: accps)
    check(devices.count == 3, "count \(devices.count)")
    // Devices with battery readings sort ahead of battery-less linked devices.
    check(devices[0].name == "MX Master 4" && devices[0].kindLabel == "MOUSE" && devices[0].batteryPercent == 70, "mouse \(devices[0])")
    check(devices[1].name == "Josh’s AirPods Pro" && devices[1].kindLabel == "AUDIO" && devices[1].leftPercent == 92 && devices[1].rightPercent == 88 && devices[1].casePercent == 64, "pods \(devices[1])")
    check(devices[2].name == "Pro Controller" && devices[2].kindLabel == "PAD" && devices[2].batteryPercent == nil && !devices[2].hasPodsBattery, "pad \(devices[2])")
    let compact = S.compactBluetoothSummary(devices)
    check(compact == "MX MASTER 4 70% · JOSH’S AIRPODS PRO 92/88 · PRO CONTROLLER", "compact: \(compact)")
}

func testSystemSpecsParseNetworkQuality() {
    let json = """
    {
      "base_rtt": 16.12,
      "dl_throughput": 211516928,
      "ul_throughput": 146316080
    }
    """.data(using: .utf8)!
    let parsed = S.parseNetworkQuality(json: json)
    check(parsed != nil, "valid json parsed")
    if let p = parsed {
        check(abs(p.downMbps - 211.516928) < 0.001, "dl")
        check(abs(p.upMbps - 146.31608) < 0.001, "ul")
        check(p.rttMs != nil && abs(p.rttMs! - 16.12) < 0.01, "rtt")
        check(S.speedTestLabel(.result(downMbps: p.downMbps, upMbps: p.upMbps, rttMs: p.rttMs)) == "212↓ 146↑", "label")
    }
    check(S.parseNetworkQuality(json: Data("{}".utf8)) == nil, "empty json nil")
    check(S.speedTestLabel(.idle) == "TEST", "idle")
    check(S.speedTestLabel(.running) == "TESTING…", "running")
    check(S.speedTestLabel(.failed("x")) == "RETRY", "failed")
}

func testSystemSpecsConfigLoading() {
    let def = AppConfig.load(data: Data("{}".utf8))
    check(def.specs.enabled && def.specs.bluetooth && def.specs.keychron && def.specs.wifiSSID && def.specs.speedTest, "defaults enabled")

    let custom = """
    {
      "specs": {
        "enabled": false,
        "bluetooth": false,
        "keychron": false,
        "wifiSSID": true,
        "speedTest": false
      }
    }
    """.data(using: .utf8)!
    let cfg = AppConfig.load(data: custom)
    check(!cfg.specs.enabled && !cfg.specs.bluetooth && !cfg.specs.keychron && cfg.specs.wifiSSID && !cfg.specs.speedTest, "parsed overrides")

    let charging = BluetoothDevice(
        id: "keychron:3434:08a0", name: "Q10 Max", kindLabel: "KBD",
        batteryPercent: 84, leftPercent: nil, rightPercent: nil, casePercent: nil,
        isCharging: true, isWirelessHID: true
    )
    let compactCharging = S.compactBluetoothSummary([charging])
    check(compactCharging == "Q10 MAX CHG 84%", "compact charging: \(compactCharging)")
}

func testKeychronHIDParseReceiverState() {
    var realPayload: [UInt8] = [0xB2, 0x01, 0x34, 0x34, 0xA0, 0x08, 0x01]
    realPayload.append(contentsOf: repeatElement(0, count: 25))
    let slots = KeychronHID.parseReceiverState(realPayload)
    check(slots == [KeychronReceiverSlot(vid: 0x3434, pid: 0x08A0, connected: true)], "real 0xB2 payload")

    let disconnected: [UInt8] = [0xB2, 0x01, 0x34, 0x34, 0xA0, 0x08, 0x00]
    check(KeychronHID.parseReceiverState(disconnected) == [KeychronReceiverSlot(vid: 0x3434, pid: 0x08A0, connected: false)], "disconnected slot")

    let multi: [UInt8] = [
        0xB2, 0x02,
        0x34, 0x34, 0xA0, 0x08, 0x01,
        0x34, 0x34, 0x10, 0x08, 0x00,
    ]
    check(KeychronHID.parseReceiverState(multi) == [
        KeychronReceiverSlot(vid: 0x3434, pid: 0x08A0, connected: true),
        KeychronReceiverSlot(vid: 0x3434, pid: 0x0810, connected: false),
    ], "multi-slot")

    check(KeychronHID.parseReceiverState([0xB3, 0x01, 0x34, 0x34, 0xA0, 0x08, 0x01]).isEmpty, "wrong opcode")
    check(KeychronHID.parseReceiverState([0xB2]).isEmpty, "short report")
    check(KeychronHID.parseReceiverState([0xB2, 0x05, 0x34, 0x34, 0xA0, 0x08, 0x01]).count == 1, "clamped by packet bytes")
}

func testKeychronHIDParseBatteryReport() {
    let discharging = KeychronHID.parseBatteryReport([0xA4, 84, 0x4C, 0x0F, 0x00, 0x04, 0x00])
    check(discharging == KeychronBatteryReport(percent: 84, voltageMv: 3916, chargingState: .notCharging, transport: .wireless24G, modelID: 0), "2.4G discharging")

    let charging = KeychronHID.parseBatteryReport([0xA4, 62, 0x10, 0x0F, 0x01, 0x01, 0x03])
    check(charging == KeychronBatteryReport(percent: 62, voltageMv: 3856, chargingState: .charging, transport: .usb, modelID: 3), "USB charging")

    let full = KeychronHID.parseBatteryReport([0xA4, 100, 0x64, 0x10, 0x02, 0x02, 0x01])
    check(full == KeychronBatteryReport(percent: 100, voltageMv: 4196, chargingState: .fullCharged, transport: .bluetooth, modelID: 1), "BT full")

    check(KeychronHID.parseBatteryReport([0xA4, 101, 0x00, 0x0F, 0x00, 0x04, 0x00]) == nil, "percent > 100 invalid")
    check(KeychronHID.parseBatteryReport([0xA1, 50, 0x00, 0x0F, 0x00, 0x04, 0x00]) == nil, "wrong opcode invalid")
    check(KeychronHID.parseBatteryReport([0xA4, 50, 0x00, 0x0F, 0x00, 0x04]) == nil, "short report invalid")
}

func testKeychronHIDNamingAndMerge() {
    check(KeychronHID.displayName(pid: 0x08A0, productName: nil, modelID: 0) == "Q10 Max", "PID 08A0")
    check(KeychronHID.displayName(pid: 0x08A0, productName: "Keychron Link ", modelID: 0) == "Q10 Max", "PID wins")
    check(KeychronHID.displayName(pid: 0x9999, productName: "Keychron Link", modelID: 3) == "K2 HE", "ignore Link, use modelID")
    check(KeychronHID.displayName(pid: 0x9999, productName: "Keychron K8 Max", modelID: 0) == "K8 Max", "strip Keychron prefix")
    check(KeychronHID.displayName(pid: 0x9999, productName: nil, modelID: 0) == "Keychron", "generic fallback")

    let usbRep = KeychronBatteryReport(percent: 82, voltageMv: 3900, chargingState: .charging, transport: .usb, modelID: 0)
    let dongleRep = KeychronBatteryReport(percent: 80, voltageMv: 3890, chargingState: .notCharging, transport: .wireless24G, modelID: 0)
    let usbDev = KeychronHID.makeDevice(pid: 0x08A0, productName: "Keychron Q10 Max", report: usbRep)
    let dongleDev = KeychronHID.makeDevice(pid: 0x08A0, productName: nil, report: dongleRep)
    check(usbDev.id == "keychron:3434:08a0" && usbDev.name == "Q10 Max" && usbDev.kindLabel == "KBD" && usbDev.isCharging && usbDev.isWirelessHID, "usbDev fields")

    // Charging entry wins even if it arrives second for the same ID.
    let dedupSameID = KeychronHID.merge(bluetooth: [], keychron: [dongleDev, usbDev])
    check(dedupSameID.count == 1 && dedupSameID[0].isCharging && dedupSameID[0].batteryPercent == 82, "same ID keeps charging")

    let mouse = BluetoothDevice(id: "mx", name: "MX Master 4", kindLabel: "MOUSE", batteryPercent: 70, leftPercent: nil, rightPercent: nil, casePercent: nil)
    let btQ10WithBatt = BluetoothDevice(id: "bt-q10", name: "Keychron Q10 Max Knob", kindLabel: "KBD", batteryPercent: 85, leftPercent: nil, rightPercent: nil, casePercent: nil)
    let btQ10NoBatt = BluetoothDevice(id: "bt-q10", name: "Keychron Q10 Max", kindLabel: "KBD", batteryPercent: nil, leftPercent: nil, rightPercent: nil, casePercent: nil)

    // BT with battery keeps BT entry without duplicating HID entry.
    let mergedKeepBT = KeychronHID.merge(bluetooth: [mouse, btQ10WithBatt], keychron: [dongleDev])
    check(mergedKeepBT == [mouse, btQ10WithBatt], "BT with battery not duplicated")

    // BT without battery gets replaced by HID entry with battery.
    let mergedReplaceBT = KeychronHID.merge(bluetooth: [mouse, btQ10NoBatt], keychron: [dongleDev])
    check(mergedReplaceBT == [mouse, dongleDev], "BT without battery replaced by HID")

    // Separate devices both kept cleanly.
    let mergedDistinct = KeychronHID.merge(bluetooth: [mouse], keychron: [dongleDev])
    check(mergedDistinct == [mouse, dongleDev], "distinct BT and Keychron kept")
}

func testKeychronHIDCacheAndIdlePolicy() {
    check(KeychronHID.wirelessBatteryTimeoutSeconds >= 1.5, "timeout covers idle radio sniff latency")
    check(KeychronHID.shouldQueryWirelessBattery(hasCachedReading: false, keyboardIdleSeconds: 300), "uncached always queries")
    check(KeychronHID.shouldQueryWirelessBattery(hasCachedReading: true, keyboardIdleSeconds: 10), "active keyboard queries")
    check(!KeychronHID.shouldQueryWirelessBattery(hasCachedReading: true, keyboardIdleSeconds: 120), "idle cached skips 0xA4")

    let dongleRep = KeychronBatteryReport(percent: 96, voltageMv: 4050, chargingState: .notCharging, transport: .wireless24G, modelID: 0)
    let wiredRep = KeychronBatteryReport(percent: 97, voltageMv: 4120, chargingState: .charging, transport: .usb, modelID: 0)
    let dongleDev = KeychronHID.makeDevice(pid: 0x08A0, productName: nil, report: dongleRep)
    let wiredDev = KeychronHID.makeDevice(pid: 0x08A0, productName: "Keychron Q10 Max", report: wiredRep)

    var cache = KeychronHIDCache()
    check(cache.apply([.reading(dongleDev)]) == [dongleDev], "stores initial reading")
    check(cache.cachedIDs == [dongleDev.id], "tracks cached ID")

    // Indefinite retention across idle polls without resetting or expiring.
    for _ in 0..<5 {
        check(cache.apply([.connectedIdle(pid: 0x08A0)]) == [dongleDev], "retains reading while connectedIdle")
    }

    // Retains reading across maxTransientMisses (3) timeouts, then drops on the 4th.
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)]) == [dongleDev], "miss 1 retained")
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)]) == [dongleDev], "miss 2 retained")
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)]) == [dongleDev], "miss 3 retained")
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)]).isEmpty, "miss 4 evicts")
    check(cache.cachedIDs.isEmpty, "cachedIDs cleared after eviction")

    // Immediately evicts when board disappears from receiver outcomes (sleep/unplug).
    _ = cache.apply([.reading(dongleDev)])
    check(cache.apply([]).isEmpty, "sleep/disconnect evicts immediately")
    check(cache.cachedIDs.isEmpty, "cachedIDs empty after disconnect")

    // Prefers wired .reading over dongle .connectedIdle for the same PID in one poll.
    _ = cache.apply([.reading(dongleDev)])
    let preferred = cache.apply([.connectedIdle(pid: 0x08A0), .reading(wiredDev)])
    check(preferred == [wiredDev], "prefers reading over connectedIdle")
}
