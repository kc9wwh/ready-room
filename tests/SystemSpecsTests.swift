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
    ("testKeychronHIDBootstrapQueryWhenUncached", testKeychronHIDBootstrapQueryWhenUncached),
    ("testKeychronHIDWirelessCooldownAndBackoff", testKeychronHIDWirelessCooldownAndBackoff),
    ("testSystemSpecsPowerGate", testSystemSpecsPowerGate),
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
    check(def.specs.keychronRefreshMinutes == 15, "default refresh 15 min")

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
    check(cfg.specs.keychronRefreshMinutes == 15, "refresh default preserved")

    let refresh = AppConfig.load(data: Data("{\"specs\":{\"keychronRefreshMinutes\":30}}".utf8))
    check(refresh.specs.keychronRefreshMinutes == 30, "parsed refresh 30")
    let clampedLow = AppConfig.load(data: Data("{\"specs\":{\"keychronRefreshMinutes\":0}}".utf8))
    check(clampedLow.specs.keychronRefreshMinutes == 1, "clamped low")
    let clampedHigh = AppConfig.load(data: Data("{\"specs\":{\"keychronRefreshMinutes\":480}}".utf8))
    check(clampedHigh.specs.keychronRefreshMinutes == 120, "clamped high")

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
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    // Once queried, only active typing after cooldown can query again.
    let pastCooldown = now.addingTimeInterval(-1)
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 10, now: now, nextWirelessQueryAt: nil), "active keyboard queries")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 34.9, now: now, nextWirelessQueryAt: pastCooldown), "just inside active window")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 35, now: now, nextWirelessQueryAt: pastCooldown), "at threshold skips")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 300, now: now, nextWirelessQueryAt: nil), "fresh uncached idle bootstraps once")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: .nan, now: now, nextWirelessQueryAt: pastCooldown), "NaN skips after first query")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: .infinity, now: now, nextWirelessQueryAt: pastCooldown), "infinite skips after first query")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 10, now: now, nextWirelessQueryAt: now.addingTimeInterval(1)), "cooldown blocks active query")

    let dongleRep = KeychronBatteryReport(percent: 96, voltageMv: 4050, chargingState: .notCharging, transport: .wireless24G, modelID: 0)
    let wiredRep = KeychronBatteryReport(percent: 97, voltageMv: 4120, chargingState: .charging, transport: .usb, modelID: 0)
    let dongleDev = KeychronHID.makeDevice(pid: 0x08A0, productName: nil, report: dongleRep)
    let wiredDev = KeychronHID.makeDevice(pid: 0x08A0, productName: "Keychron Q10 Max", report: wiredRep)

    var cache = KeychronHIDCache()
    check(cache.apply([.reading(dongleDev)], now: now) == [dongleDev], "stores initial reading")
    check(cache.cachedIDs == [dongleDev.id], "tracks cached ID")

    // Indefinite retention across idle polls without resetting or expiring.
    for _ in 0..<5 {
        check(cache.apply([.connectedIdle(pid: 0x08A0)], now: now) == [dongleDev], "retains reading while connectedIdle")
    }

    // Retains reading across maxTransientMisses (3) timeouts, then drops on the 4th.
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: now) == [dongleDev], "miss 1 retained")
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: now) == [dongleDev], "miss 2 retained")
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: now) == [dongleDev], "miss 3 retained")
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: now).isEmpty, "miss 4 evicts")
    check(cache.cachedIDs.isEmpty, "cachedIDs cleared after eviction")

    // Immediately evicts when board disappears from receiver outcomes (sleep/unplug).
    _ = cache.apply([.reading(dongleDev)], now: now)
    check(cache.apply([], now: now).isEmpty, "sleep/disconnect evicts immediately")
    check(cache.cachedIDs.isEmpty, "cachedIDs empty after disconnect")
    check(cache.nextWirelessQueryAtByID.isEmpty, "disconnect clears cooldown")

    // Prefers wired .reading over dongle .connectedIdle for the same PID in one poll.
    _ = cache.apply([.reading(dongleDev)], now: now)
    let preferred = cache.apply([.connectedIdle(pid: 0x08A0), .reading(wiredDev)], now: now)
    check(preferred == [wiredDev], "prefers reading over connectedIdle")
}

func testKeychronHIDBootstrapQueryWhenUncached() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    // Fresh launch/reconnect has no cached reading and no cooldown: fetch once even if idle.
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 300, now: now, nextWirelessQueryAt: nil), "fresh uncached idle bootstraps one reading")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: .infinity, now: now, nextWirelessQueryAt: nil), "fresh uncached non-finite bootstraps once")

    // Once a reading or timeout has set a cooldown, idle/non-finite never bypasses it.
    let future = now.addingTimeInterval(900)
    let past = now.addingTimeInterval(-1)
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 300, now: now, nextWirelessQueryAt: past), "idle blocked once queried")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: .nan, now: now, nextWirelessQueryAt: past), "NaN blocked once queried")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: .infinity, now: now, nextWirelessQueryAt: past), "infinite blocked once queried")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 10, now: now, nextWirelessQueryAt: future), "future cooldown blocks active")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 10, now: now, nextWirelessQueryAt: past), "active after cooldown queries")
}

func testKeychronHIDWirelessCooldownAndBackoff() {
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    let rep = KeychronBatteryReport(percent: 90, voltageMv: 3980, chargingState: .notCharging, transport: .wireless24G, modelID: 0)
    let dev = KeychronHID.makeDevice(pid: 0x08A0, productName: nil, report: rep)
    let id = dev.id

    var cache = KeychronHIDCache()
    check(cache.apply([.reading(dev)], now: t0) == [dev], "reading stored")
    check(cache.nextWirelessQueryAtByID[id] == t0.addingTimeInterval(900), "default 15-min cooldown")

    // Active typing still respects cooldown until it expires.
    let next = cache.nextWirelessQueryAtByID[id]
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 5, now: t0.addingTimeInterval(899), nextWirelessQueryAt: next), "inside cooldown")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 5, now: t0.addingTimeInterval(900), nextWirelessQueryAt: next), "cooldown elapsed")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 40, now: t0.addingTimeInterval(900), nextWirelessQueryAt: next), "idle still blocks after cooldown")

    // connectedIdle leaves cooldown untouched.
    check(cache.apply([.connectedIdle(pid: 0x08A0)], now: t0.addingTimeInterval(100)) == [dev], "idle retains")
    check(cache.nextWirelessQueryAtByID[id] == t0.addingTimeInterval(900), "idle keeps cooldown")

    // Timeouts back off 5m -> 10m -> 15m while retaining the reading, then evict the reading but keep cooldown.
    let t1 = t0.addingTimeInterval(900)
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: t1) == [dev], "miss 1 retains")
    check(cache.nextWirelessQueryAtByID[id] == t1.addingTimeInterval(300), "miss 1 backoff 5m")
    let t2 = t1.addingTimeInterval(300)
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: t2) == [dev], "miss 2 retains")
    check(cache.nextWirelessQueryAtByID[id] == t2.addingTimeInterval(600), "miss 2 backoff 10m")
    let t3 = t2.addingTimeInterval(600)
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: t3) == [dev], "miss 3 retains")
    check(cache.nextWirelessQueryAtByID[id] == t3.addingTimeInterval(900), "miss 3 backoff 15m")
    let t4 = t3.addingTimeInterval(900)
    check(cache.apply([.connectedTimedOut(pid: 0x08A0)], now: t4).isEmpty, "miss 4 evicts reading")
    check(cache.cachedIDs.isEmpty, "reading cleared")
    check(cache.nextWirelessQueryAtByID[id] == t4.addingTimeInterval(900), "post-eviction cooldown retained")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 5, now: t4.addingTimeInterval(30), nextWirelessQueryAt: cache.nextWirelessQueryAtByID[id]), "no 30s retry loop while active")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 5, now: t4.addingTimeInterval(900), nextWirelessQueryAt: cache.nextWirelessQueryAtByID[id]), "retries after cooldown when active")

    // Disconnect/sleep evicts everything, including the cooldown, so the next keypress wakes it once.
    check(cache.apply([.reading(dev)], now: t0) == [dev], "restored reading")
    check(cache.apply([], now: t0.addingTimeInterval(60)).isEmpty, "sleep evicts")
    check(cache.nextWirelessQueryAtByID.isEmpty, "sleep clears cooldown")
    check(KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 5, now: t0.addingTimeInterval(61), nextWirelessQueryAt: cache.nextWirelessQueryAtByID[id]), "first keypress after wake queries immediately")

    // First poll timeout without a cached reading also backs off instead of retrying every 30 s.
    var fresh = KeychronHIDCache()
    check(fresh.apply([.connectedTimedOut(pid: 0x08A0)], now: t0).isEmpty, "no reading to show")
    check(fresh.cachedIDs.isEmpty, "no cached reading")
    let freshNext = fresh.nextWirelessQueryAtByID[id]
    check(freshNext == t0.addingTimeInterval(300), "uncached timeout backs off 5m")
    check(!KeychronHID.shouldQueryWirelessBattery(keyboardIdleSeconds: 5, now: t0.addingTimeInterval(30), nextWirelessQueryAt: freshNext), "does not retry every 30s")

    // Custom shorter refresh interval caps backoff at the interval.
    var fast = KeychronHIDCache()
    fast.setRefreshInterval(300)
    check(fast.apply([.reading(dev)], now: t0) == [dev], "reading with 5m interval")
    check(fast.nextWirelessQueryAtByID[id] == t0.addingTimeInterval(300), "custom cooldown")
    let backoffAt = t0.addingTimeInterval(300)
    _ = fast.apply([.connectedTimedOut(pid: 0x08A0)], now: backoffAt)
    check(fast.nextWirelessQueryAtByID[id] == backoffAt.addingTimeInterval(300), "miss 1 capped at 5m")
    let backoffAt2 = backoffAt.addingTimeInterval(300)
    _ = fast.apply([.connectedTimedOut(pid: 0x08A0)], now: backoffAt2)
    check(fast.nextWirelessQueryAtByID[id] == backoffAt2.addingTimeInterval(300), "miss 2 capped at refresh interval")
}

func testSystemSpecsPowerGate() {
    var gate = SystemSpecsPowerGate()
    check(gate.shouldCollect, "collects when display awake and unlocked")

    gate.displayDidSleep()
    check(!gate.shouldCollect, "display sleep pauses")
    gate.displayDidWake()
    check(gate.shouldCollect, "display wake resumes")

    gate.screenDidLock()
    check(!gate.shouldCollect, "screen lock pauses")
    gate.screenDidUnlock()
    check(gate.shouldCollect, "screen unlock resumes")

    gate.sessionDidResignActive()
    check(!gate.shouldCollect, "inactive session pauses")
    gate.sessionDidBecomeActive()
    check(gate.shouldCollect, "active session resumes")

    gate.systemWillSleep()
    check(!gate.shouldCollect, "system sleep pauses")
    gate.systemDidWake()
    check(gate.shouldCollect, "system wake resumes")

    // Overlapping conditions: resumes only when all are clear.
    gate.displayDidSleep()
    gate.screenDidLock()
    gate.displayDidWake()
    check(!gate.shouldCollect, "stays paused while locked after display wake")
    gate.screenDidUnlock()
    check(gate.shouldCollect, "resumes when lock clears")
}
