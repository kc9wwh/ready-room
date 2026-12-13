import AppKit
import CoreLocation
import Foundation
import IOKit.ps

/// Owns the DIAG telemetry timers, power-source listener, Location Services authorization, and on-demand speed test.
/// Passed un-observed into CommsSidePanelRoot so 2 s updates only redraw CommsDiagSection.
@MainActor
final class SystemSpecsModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var snapshot: SystemSpecsSnapshot
    @Published var speedTest: SpeedTestState = .idle

    private let isPreview: Bool
    private var active = false
    private var config = SystemSpecsConfig()
    private var fastTimer: Timer?
    private var mediumTimer: Timer?
    private var slowTimer: Timer?
    private var warmupWork: DispatchWorkItem?
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var powerBox: PowerSourceBox?
    private var prevCPU: CPUTicks?
    private var prevNet: (iface: String, rx: UInt64, tx: UInt64, at: Date)?
    private var lastDownRate: Double = 0
    private var lastUpRate: Double = 0
    private var bluetoothInFlight = false
    private var keychronCache = KeychronHIDCache()
    private var speedTestProcess: Process?
    private var speedTestGeneration = 0
    private var locationManager: CLLocationManager?

    private final class PowerSourceBox {
        weak var model: SystemSpecsModel?
        init(_ model: SystemSpecsModel) { self.model = model }
    }

    override init() {
        self.isPreview = false
        self.snapshot = .empty
        super.init()
    }

    /// Fixed snapshot for offline renders (tools/comms); never starts timers or prompts.
    init(preview: SystemSpecsSnapshot) {
        self.isPreview = true
        self.snapshot = preview
        super.init()
    }

    func setActive(_ on: Bool, config: SystemSpecsConfig) {
        guard !isPreview else { return }
        let want = on && config.enabled
        let configChanged = self.config != config
        self.config = config

        if !want {
            guard active else { return }
            active = false
            stopCollectors()
            return
        }

        if !active {
            active = true
            startCollectors()
            refreshAll()
        } else if configChanged {
            refreshNetwork(sampleRates: false)
            if !config.keychron {
                keychronCache.reset()
            }
            if config.bluetooth || config.keychron {
                refreshBluetooth()
            } else {
                snapshot.bluetooth = []
            }
        }
    }

    func requestLocationAccess() {
        guard !isPreview else { return }
        let lm = ensureLocationManager()
        switch lm.authorizationStatus {
        case .notDetermined:
            NSApp.activate(ignoringOtherApps: true)
            lm.requestWhenInUseAuthorization()
        case .denied, .restricted:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                NSWorkspace.shared.open(url)
            }
        case .authorizedAlways, .authorized:
            refreshNetwork(sampleRates: false)
        @unknown default:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.refreshNetwork(sampleRates: false)
        }
    }

    func toggleSpeedTest() {
        guard !isPreview else { return }
        if case .running = speedTest {
            speedTestGeneration += 1
            speedTestProcess?.terminate()
            speedTestProcess = nil
            speedTest = .idle
            return
        }
        speedTestGeneration += 1
        let gen = speedTestGeneration
        speedTest = .running
        speedTestProcess = SystemSpecsCollector.startNetworkQuality { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, self.speedTestGeneration == gen else { return }
                self.speedTestProcess = nil
                switch result {
                case .success(let r):
                    self.speedTest = .result(downMbps: r.downMbps, upMbps: r.upMbps, rttMs: r.rttMs)
                case .failure:
                    self.speedTest = .failed("FAILED")
                }
            }
        }
    }

    func shutdown() {
        active = false
        stopCollectors()
        speedTestGeneration += 1
        speedTestProcess?.terminate()
        speedTestProcess = nil
    }

    // MARK: - Collectors

    private func startCollectors() {
        stopCollectors()
        prevCPU = SystemSpecsCollector.readCPUTicks()
        sampleNetworkRates(updateSnapshot: false)

        fastTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tickFast() }
        }
        mediumTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tickMedium() }
        }
        slowTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tickSlow() }
        }

        // First delta after 0.4 s so CPU and network rates settle immediately when the panel opens.
        let warmup = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.active else { return }
                self.tickFast()
            }
        }
        warmupWork = warmup
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: warmup)

        installPowerSourceObserver()
    }

    private func stopCollectors() {
        warmupWork?.cancel()
        warmupWork = nil
        fastTimer?.invalidate()
        fastTimer = nil
        mediumTimer?.invalidate()
        mediumTimer = nil
        slowTimer?.invalidate()
        slowTimer = nil
        if let src = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            powerSourceRunLoopSource = nil
        }
        powerBox = nil
        keychronCache.reset()
    }

    private func installPowerSourceObserver() {
        let box = PowerSourceBox(self)
        powerBox = box
        let ptr = Unmanaged.passUnretained(box).toOpaque()
        if let unmanaged = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let box = Unmanaged<PowerSourceBox>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor [weak box] in
                box?.model?.refreshBattery()
            }
        }, ptr) {
            let src = unmanaged.takeRetainedValue()
            powerSourceRunLoopSource = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        }
    }

    private func refreshAll() {
        tickFast()
        tickMedium()
        tickSlow()
    }

    private func tickFast() {
        var next = snapshot
        if let current = SystemSpecsCollector.readCPUTicks() {
            if let prev = prevCPU {
                let pct = SystemSpecsLogic.cpuUsage(previous: prev, current: current)
                next.cpu = CPUSample(usagePercent: pct, cores: SystemSpecsCollector.coreCount())
            } else if next.cpu == nil {
                next.cpu = CPUSample(usagePercent: 0, cores: SystemSpecsCollector.coreCount())
            }
            prevCPU = current
        }
        if let mem = SystemSpecsCollector.readMemory() {
            next.memory = mem
        }
        snapshot = next
        sampleNetworkRates(updateSnapshot: true)
    }

    private func tickMedium() {
        refreshBattery()
        refreshNetwork(sampleRates: false)
    }

    private func tickSlow() {
        if let disk = SystemSpecsCollector.readDisk() {
            snapshot.disk = disk
        }
        if !config.keychron {
            keychronCache.reset()
        }
        if config.bluetooth || config.keychron {
            refreshBluetooth()
        } else if !snapshot.bluetooth.isEmpty {
            snapshot.bluetooth = []
        }
    }

    private func refreshBattery() {
        snapshot.battery = SystemSpecsCollector.readBattery()
    }

    private func sampleNetworkRates(updateSnapshot: Bool) {
        let now = Date()
        let iface = SystemSpecsCollector.primaryInterface() ?? ""
        if iface.isEmpty {
            prevNet = nil
            lastDownRate = 0
            lastUpRate = 0
            if updateSnapshot { refreshNetwork(sampleRates: false) }
            return
        }
        if let bytes = SystemSpecsCollector.readInterfaceBytes(named: iface) {
            if let prev = prevNet, prev.iface == iface {
                let elapsed = now.timeIntervalSince(prev.at)
                lastDownRate = SystemSpecsLogic.byteRate(previous: prev.rx, current: bytes.rx, elapsed: elapsed)
                lastUpRate = SystemSpecsLogic.byteRate(previous: prev.tx, current: bytes.tx, elapsed: elapsed)
            }
            prevNet = (iface: iface, rx: bytes.rx, tx: bytes.tx, at: now)
        }
        if updateSnapshot {
            refreshNetwork(sampleRates: false)
        }
    }

    private func refreshNetwork(sampleRates: Bool) {
        if sampleRates { sampleNetworkRates(updateSnapshot: false) }
        let auth = locationAuthState()
        let sample = SystemSpecsCollector.readNetwork(
            downRate: lastDownRate,
            upRate: lastUpRate,
            includeSSID: config.wifiSSID,
            locationAuthorized: auth.authorized,
            locationDenied: auth.denied
        )
        if snapshot.network != sample {
            snapshot.network = sample
        }
    }

    private func refreshBluetooth() {
        guard !bluetoothInFlight else { return }
        bluetoothInFlight = true
        let wantBT = config.bluetooth
        let wantKC = config.keychron
        let cachedIDs = wantKC ? keychronCache.cachedIDs : []
        let idle = wantKC ? SystemSpecsCollector.keyboardIdleSeconds() : 0
        Task { [weak self] in
            let result = await SystemSpecsCollector.readPeripherals(
                bluetooth: wantBT,
                keychron: wantKC,
                cachedKeychronIDs: cachedIDs,
                keyboardIdleSeconds: idle
            )
            guard let self else { return }
            self.bluetoothInFlight = false
            guard self.active else { return }
            let kcDevices = self.config.keychron ? self.keychronCache.apply(result.keychron) : []
            if !self.config.keychron {
                self.keychronCache.reset()
            }
            let btDevices = self.config.bluetooth ? result.bluetooth : []
            guard self.config.bluetooth || self.config.keychron else {
                if !self.snapshot.bluetooth.isEmpty {
                    self.snapshot.bluetooth = []
                }
                return
            }
            let devices = KeychronHID.merge(bluetooth: btDevices, keychron: kcDevices)
            if self.snapshot.bluetooth != devices {
                self.snapshot.bluetooth = devices
            }
        }
    }

    private func ensureLocationManager() -> CLLocationManager {
        if let lm = locationManager { return lm }
        let lm = CLLocationManager()
        lm.delegate = self
        locationManager = lm
        return lm
    }

    private func locationAuthState() -> (authorized: Bool, denied: Bool) {
        guard config.wifiSSID else { return (false, false) }
        let status = ensureLocationManager().authorizationStatus
        switch status {
        case .authorizedAlways, .authorized:
            return (true, false)
        case .denied, .restricted:
            return (false, true)
        case .notDetermined:
            return (false, false)
        @unknown default:
            return (false, false)
        }
    }
}
