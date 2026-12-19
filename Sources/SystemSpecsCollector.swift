import CoreGraphics
import CoreWLAN
import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration

enum NetworkQualityError: Error {
    case unavailable
    case failed
}

/// Reads macOS hardware, network, battery, and Bluetooth telemetry without blocking the main thread.
enum SystemSpecsCollector {
    static func coreCount() -> Int {
        ProcessInfo.processInfo.processorCount
    }

    static func readCPUTicks() -> CPUTicks? {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &numCPUInfo)
        guard kr == KERN_SUCCESS, let info = cpuInfo else { return nil }
        defer {
            let size = vm_size_t(Int(numCPUInfo) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }
        var active: UInt64 = 0
        var idle: UInt64 = 0
        for i in 0..<Int(numCPUs) {
            let base = i * Int(CPU_STATE_MAX)
            let user = UInt64(max(0, info[base + Int(CPU_STATE_USER)]))
            let sys = UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))
            let idleTicks = UInt64(max(0, info[base + Int(CPU_STATE_IDLE)]))
            active += user + sys + nice
            idle += idleTicks
        }
        return CPUTicks(active: active, idle: idle)
    }

    static func readMemory() -> MemorySample? {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let pageSize = UInt64(vm_kernel_page_size)
        let used = SystemSpecsLogic.memoryUsedBytes(
            internalPages: UInt64(vmStats.internal_page_count),
            purgeablePages: UInt64(vmStats.purgeable_count),
            wiredPages: UInt64(vmStats.wire_count),
            compressedPages: UInt64(vmStats.compressor_page_count),
            pageSize: pageSize
        )
        return MemorySample(usedBytes: used, totalBytes: ProcessInfo.processInfo.physicalMemory)
    }

    static func readDisk() -> DiskSample? {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let vals = try? url.resourceValues(forKeys: keys),
              let total = vals.volumeTotalCapacity, total > 0 else { return nil }
        let avail = vals.volumeAvailableCapacityForImportantUsage ?? vals.volumeAvailableCapacity.map(Int64.init) ?? 0
        return DiskSample(availableBytes: UInt64(max(0, avail)), totalBytes: UInt64(total))
    }

    static func readBattery() -> BatterySample? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let cap = (desc[kIOPSCurrentCapacityKey] as? NSNumber)?.intValue ?? 0
            let isCharging = (desc[kIOPSIsChargingKey] as? NSNumber)?.boolValue ?? false
            let isCharged = (desc[kIOPSIsChargedKey] as? NSNumber)?.boolValue ?? false
            let sourceState = desc[kIOPSPowerSourceStateKey] as? String
            let isPluggedIn = sourceState == kIOPSACPowerValue
            let timeKey = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let rawTime = (desc[timeKey] as? NSNumber)?.intValue
            let minutes = rawTime.flatMap { $0 > 0 && $0 < 10_000 ? $0 : nil }
            let watts = isPluggedIn ? readAdapterWatts() : nil
            return BatterySample(
                percent: min(100, max(0, cap)),
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                isCharged: isCharged,
                timeRemainingMinutes: minutes,
                watts: watts
            )
        }
        return nil
    }

    private static func readAdapterWatts() -> Int? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let details = IORegistryEntryCreateCFProperty(
            service, "AdapterDetails" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [String: Any] else { return nil }
        return (details["Watts"] as? NSNumber)?.intValue
    }

    static func primaryInterface() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "ReadyRoomDiag" as CFString, nil, nil),
              let dict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] else {
            return nil
        }
        return dict["PrimaryInterface"] as? String
    }

    /// Reads 64-bit RX/TX byte counters via `NET_RT_IFLIST2` (avoids 32-bit `getifaddrs` wrap at 4 GB).
    static func readInterfaceBytes(named target: String) -> (rx: UInt64, tx: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len: size_t = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, UInt32(mib.count), &buf, &len, nil, 0) == 0 else { return nil }

        return buf.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr.self).pointee
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0, offset + msgLen <= len else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2 && msgLen >= MemoryLayout<if_msghdr2>.size {
                    let ifm2 = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr2.self).pointee
                    let sdlOffset = offset + MemoryLayout<if_msghdr2>.size
                    if sdlOffset + MemoryLayout<sockaddr_dl>.size <= offset + msgLen {
                        let sdl = base.advanced(by: sdlOffset).assumingMemoryBound(to: sockaddr_dl.self).pointee
                        if sdl.sdl_family == UInt8(AF_LINK),
                           let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) {
                            let nameLen = Int(sdl.sdl_nlen)
                            let nameStart = sdlOffset + dataOffset
                            if nameLen > 0 && nameStart + nameLen <= offset + msgLen {
                                let nameData = Data(bytes: base.advanced(by: nameStart), count: nameLen)
                                if String(data: nameData, encoding: .utf8) == target {
                                    return (ifm2.ifm_data.ifi_ibytes, ifm2.ifm_data.ifi_obytes)
                                }
                            }
                        }
                    }
                }
                offset += msgLen
            }
            return nil
        }
    }

    static func readNetwork(downRate: Double, upRate: Double, includeSSID: Bool,
                            locationAuthorized: Bool, locationDenied: Bool) -> NetworkSample {
        guard let primary = primaryInterface() else {
            return NetworkSample(
                kind: .offline, interfaceName: "", ssid: nil, bandLabel: "OFFLINE",
                rssi: nil, txRateMbps: nil, downBytesPerSec: 0, upBytesPerSec: 0,
                locationAuthorized: locationAuthorized, locationDenied: locationDenied
            )
        }
        if let iface = CWWiFiClient.shared().interface(), iface.interfaceName == primary {
            let ssid = includeSSID ? iface.ssid() : nil
            let rssiVal = iface.rssiValue()
            let rssi: Int? = rssiVal < 0 ? rssiVal : nil
            let tx = iface.transmitRate()
            return NetworkSample(
                kind: .wifi,
                interfaceName: primary,
                ssid: ssid,
                bandLabel: wifiBandLabel(iface),
                rssi: rssi,
                txRateMbps: tx > 0 ? tx : nil,
                downBytesPerSec: downRate,
                upBytesPerSec: upRate,
                locationAuthorized: locationAuthorized,
                locationDenied: locationDenied
            )
        }
        return NetworkSample(
            kind: .ethernet,
            interfaceName: primary,
            ssid: nil,
            bandLabel: "ETHERNET · \(primary.uppercased())",
            rssi: nil,
            txRateMbps: nil,
            downBytesPerSec: downRate,
            upBytesPerSec: upRate,
            locationAuthorized: locationAuthorized,
            locationDenied: locationDenied
        )
    }

    private static func wifiBandLabel(_ iface: CWInterface) -> String {
        guard iface.powerOn() else { return "WI-FI OFF" }
        let band: String = {
            switch iface.wlanChannel()?.channelBand {
            case .band6GHz: return "6 GHZ"
            case .band5GHz: return "5 GHZ"
            case .band2GHz: return "2.4 GHZ"
            default: return ""
            }
        }()
        let mode = iface.activePHYMode()
        let gen: String = {
            if mode.rawValue >= 7 { return "WI-FI 7" }
            switch mode {
            case .mode11ax: return band == "6 GHZ" ? "WI-FI 6E" : "WI-FI 6"
            case .mode11ac: return "WI-FI 5"
            case .mode11n: return "WI-FI 4"
            case .modeNone: return "WI-FI"
            default: return "WI-FI"
            }
        }()
        return band.isEmpty ? gen : "\(gen) · \(band)"
    }

    static func keyboardIdleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    }

    static func readPeripherals(
        bluetooth: Bool,
        keychron: Bool,
        keychronNextQueryAtByID: [String: Date],
        keyboardIdleSeconds: Double,
        now: Date
    ) async -> (bluetooth: [BluetoothDevice], keychron: [KeychronPollOutcome]) {
        async let btDevices: [BluetoothDevice] = bluetooth ? readBluetooth() : []
        async let kcOutcomes: [KeychronPollOutcome] = keychron
            ? KeychronHIDCollector.readOutcomes(
                nextQueryAtByID: keychronNextQueryAtByID,
                keyboardIdleSeconds: keyboardIdleSeconds,
                now: now
            )
            : []
        return await (btDevices, kcOutcomes)
    }

    static func readBluetooth() async -> [BluetoothDevice] {
        async let profiler = runCommand(path: "/usr/sbin/system_profiler", arguments: ["SPBluetoothDataType", "-json"], timeout: 5)
        async let accps = runCommand(path: "/usr/bin/pmset", arguments: ["-g", "accps"], timeout: 5)
        let (profData, accpsData) = await (profiler, accps)
        let accpsText = accpsData.flatMap { String(data: $0, encoding: .utf8) }
        return SystemSpecsLogic.parseBluetooth(profilerJSON: profData, accpsText: accpsText)
    }

    @discardableResult
    static func startNetworkQuality(
        completion: @escaping @Sendable (Result<(downMbps: Double, upMbps: Double, rttMs: Double?), NetworkQualityError>) -> Void
    ) -> Process? {
        let path = "/usr/bin/networkQuality"
        guard FileManager.default.isExecutableFile(atPath: path) else {
            completion(.failure(.unavailable))
            return nil
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = ["-c", "-M", "8"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        DispatchQueue.global(qos: .utility).async {
            let timeout = DispatchWorkItem {
                if proc.isRunning { proc.terminate() }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20, execute: timeout)
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                timeout.cancel()
                if proc.terminationStatus == 0, let parsed = SystemSpecsLogic.parseNetworkQuality(json: data) {
                    completion(.success(parsed))
                } else {
                    completion(.failure(.failed))
                }
            } catch {
                timeout.cancel()
                completion(.failure(.failed))
            }
        }
        return proc
    }

    private static func runCommand(path: String, arguments: [String], timeout: TimeInterval) async -> Data? {
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: path)
                proc.arguments = arguments
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = FileHandle.nullDevice

                let lock = NSLock()
                var done = false
                let finish: (Data?) -> Void = { data in
                    lock.lock()
                    let shouldResume = !done
                    done = true
                    lock.unlock()
                    if shouldResume { continuation.resume(returning: data) }
                }

                let timeoutWork = DispatchWorkItem {
                    if proc.isRunning { proc.terminate() }
                    finish(nil)
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

                do {
                    try proc.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    timeoutWork.cancel()
                    finish(proc.terminationStatus == 0 ? data : nil)
                } catch {
                    timeoutWork.cancel()
                    finish(nil)
                }
            }
        }
    }
}
