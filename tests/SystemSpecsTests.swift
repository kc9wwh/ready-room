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
    check(def.specs.enabled && def.specs.bluetooth && def.specs.wifiSSID && def.specs.speedTest, "defaults enabled")

    let custom = """
    {
      "specs": {
        "enabled": false,
        "bluetooth": false,
        "wifiSSID": true,
        "speedTest": false
      }
    }
    """.data(using: .utf8)!
    let cfg = AppConfig.load(data: custom)
    check(!cfg.specs.enabled && !cfg.specs.bluetooth && cfg.specs.wifiSSID && !cfg.specs.speedTest, "parsed overrides")
}
