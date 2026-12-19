import Foundation
import IOKit
import IOKit.hid

/// Reads Keychron QMK battery telemetry over the Raw HID (`0xFF60 / 0x0061`) interface on USB or Keychron Link 2.4 GHz.
enum KeychronHIDCollector {
    private static let runLoopModeName = "ReadyRoomKeychronHID" as CFString
    private static let runLoopMode = CFRunLoopMode(rawValue: runLoopModeName)
    private static let bufferSize = 64

    private final class ReportBox {
        let runLoop: CFRunLoop
        var reports: [[UInt8]] = []

        init(runLoop: CFRunLoop) {
            self.runLoop = runLoop
        }
    }

    private static let inputCallback: IOHIDReportCallback = { context, result, _, _, _, reportPtr, reportLength in
        guard result == kIOReturnSuccess,
              let context,
              reportLength > 0 else { return }
        let box = Unmanaged<ReportBox>.fromOpaque(context).takeUnretainedValue()
        let bytes = Array(UnsafeBufferPointer(start: reportPtr, count: Int(reportLength)))
        box.reports.append(bytes)
        CFRunLoopStop(box.runLoop)
    }

    static func readOutcomes(
        nextQueryAtByID: [String: Date],
        keyboardIdleSeconds: Double,
        now: Date
    ) async -> [KeychronPollOutcome] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: readOutcomesSync(
                    nextQueryAtByID: nextQueryAtByID,
                    keyboardIdleSeconds: keyboardIdleSeconds,
                    now: now
                ))
            }
        }
    }

    private static func readOutcomesSync(
        nextQueryAtByID: [String: Date],
        keyboardIdleSeconds: Double,
        now: Date
    ) -> [KeychronPollOutcome] {
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: Int(KeychronHID.vendorID),
            kIOHIDDeviceUsagePageKey: KeychronHID.rawHIDUsagePage,
            kIOHIDDeviceUsageKey: KeychronHID.rawHIDUsage,
        ]
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return []
        }
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard let deviceSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return []
        }

        // Query direct USB keyboards before the 2.4 GHz receiver so wired state wins on merge.
        let candidates = deviceSet.compactMap { dev -> (device: IOHIDDevice, pid: UInt16, product: String?)? in
            guard let pid = (IOHIDDeviceGetProperty(dev, kIOHIDProductIDKey as CFString) as? NSNumber)?.uint16Value,
                  pid != KeychronHID.ultraLinkReceiverPID else { return nil }
            let product = IOHIDDeviceGetProperty(dev, kIOHIDProductKey as CFString) as? String
            return (dev, pid, product)
        }.sorted { lhs, rhs in
            let lIsDongle = lhs.pid == KeychronHID.linkReceiverPID
            let rIsDongle = rhs.pid == KeychronHID.linkReceiverPID
            if lIsDongle != rIsDongle { return !lIsDongle }
            return lhs.pid < rhs.pid
        }

        var results: [KeychronPollOutcome] = []
        var wiredAnsweredPIDs = Set<UInt16>()
        for entry in candidates {
            if let outcome = queryDevice(
                entry.device,
                pid: entry.pid,
                productName: entry.product,
                nextQueryAtByID: nextQueryAtByID,
                keyboardIdleSeconds: keyboardIdleSeconds,
                now: now,
                wiredAnsweredPIDs: wiredAnsweredPIDs
            ) {
                results.append(outcome)
                if entry.pid != KeychronHID.linkReceiverPID, case .reading = outcome {
                    wiredAnsweredPIDs.insert(entry.pid)
                }
            }
        }
        return results
    }

    private static func queryDevice(
        _ device: IOHIDDevice,
        pid: UInt16,
        productName: String?,
        nextQueryAtByID: [String: Date],
        keyboardIdleSeconds: Double,
        now: Date,
        wiredAnsweredPIDs: Set<UInt16>
    ) -> KeychronPollOutcome? {
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return nil
        }

        let currentRunLoop = CFRunLoopGetCurrent()!
        let box = ReportBox(runLoop: currentRunLoop)
        let context = Unmanaged.passRetained(box).toOpaque()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        buffer.initialize(repeating: 0, count: bufferSize)

        IOHIDDeviceScheduleWithRunLoop(device, currentRunLoop, runLoopModeName)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, inputCallback, context)
        defer {
            IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, currentRunLoop, runLoopModeName)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            buffer.deinitialize(count: bufferSize)
            buffer.deallocate()
            Unmanaged<ReportBox>.fromOpaque(context).release()
        }

        if pid == KeychronHID.linkReceiverPID {
            guard let statePacket = query(device: device, box: box, opcode: KeychronHID.cmdReceiverState, timeoutSeconds: 0.25) else {
                return nil
            }
            let slots = KeychronHID.parseReceiverState(statePacket)
            guard let connectedSlot = slots.first(where: { $0.connected && $0.vid == KeychronHID.vendorID }) else {
                // Only query the keyboard if the dongle says it is awake/connected.
                return nil
            }
            if wiredAnsweredPIDs.contains(connectedSlot.pid) {
                return .connectedIdle(pid: connectedSlot.pid)
            }
            let id = KeychronHID.deviceID(pid: connectedSlot.pid)
            guard KeychronHID.shouldQueryWirelessBattery(
                keyboardIdleSeconds: keyboardIdleSeconds,
                now: now,
                nextWirelessQueryAt: nextQueryAtByID[id]
            ) else {
                return .connectedIdle(pid: connectedSlot.pid)
            }
            guard let batPacket = query(
                device: device,
                box: box,
                opcode: KeychronHID.cmdGetBattery,
                timeoutSeconds: KeychronHID.wirelessBatteryTimeoutSeconds
            ),
                  let report = KeychronHID.parseBatteryReport(batPacket) else {
                return .connectedTimedOut(pid: connectedSlot.pid)
            }
            return .reading(KeychronHID.makeDevice(pid: connectedSlot.pid, productName: nil, report: report))
        } else {
            guard let batPacket = query(
                device: device,
                box: box,
                opcode: KeychronHID.cmdGetBattery,
                timeoutSeconds: KeychronHID.wiredBatteryTimeoutSeconds
            ),
                  let report = KeychronHID.parseBatteryReport(batPacket) else {
                return nil
            }
            return .reading(KeychronHID.makeDevice(pid: pid, productName: productName, report: report))
        }
    }

    private static func query(device: IOHIDDevice, box: ReportBox, opcode: UInt8, timeoutSeconds: TimeInterval) -> [UInt8]? {
        box.reports.removeAll(keepingCapacity: true)
        var out = [UInt8](repeating: 0, count: KeychronHID.reportLength)
        out[0] = opcode

        let kr = out.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnError }
            return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, base, ptr.count)
        }
        guard kr == kIOReturnSuccess else { return nil }

        let deadline = CFAbsoluteTimeGetCurrent() + timeoutSeconds
        while true {
            if let match = box.reports.first(where: { $0.first == opcode }) {
                return match
            }
            let remaining = deadline - CFAbsoluteTimeGetCurrent()
            guard remaining > 0 else { return nil }
            CFRunLoopRunInMode(runLoopMode, remaining, true)
        }
    }
}
