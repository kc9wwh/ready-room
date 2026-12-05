import AVFoundation

// The microphone, only while COMMS is listening. Input is converted to 16 kHz mono and kept in memory;
// the WAV for the upload is built from it and never written to disk.

@MainActor
final class MicRecorder: CommsRecorder {
    static let sampleRate = 16_000.0
    /// Shorter than this is a slip, not a request.
    static let minimumSeconds = 0.25

    var maxSeconds: Double = 60
    private var engine: AVAudioEngine?
    private var sink: RecordingSink?
    private var routeObserver: NSObjectProtocol?

    var access: MicAccess {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .notDetermined: return .undetermined
        default: return .denied
        }
    }

    func requestAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func start(level: @escaping (Float) -> Void, limit: @escaping () -> Void) throws {
        cancel()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { throw CommsRecorderError.noInput }
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.sampleRate, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw CommsRecorderError.failed("Can't convert \(Int(inFormat.sampleRate)) Hz input")
        }
        converter.downmix = true
        let sink = RecordingSink(maxFrames: Int(maxSeconds * Self.sampleRate), converter: converter, outFormat: outFormat,
                                 level: level, limit: limit)
        input.installTap(onBus: 0, bufferSize: 1024, format: inFormat) { buffer, _ in sink.consume(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw CommsRecorderError.failed(error.localizedDescription)
        }
        self.engine = engine
        self.sink = sink
        // The input changed under it (headset plugged in or out): the engine has stopped, so send what was heard.
        routeObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                                               queue: .main) { _ in
            MainActor.assumeIsolated { limit() }
        }
    }

    func stop() -> Data? {
        let samples = halt()
        guard Double(samples.count) >= Self.minimumSeconds * Self.sampleRate else { return nil }
        return WAV.encode(pcm16: samples, sampleRate: Int(Self.sampleRate))
    }

    func cancel() {
        _ = halt()
    }

    private func halt() -> [Int16] {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        routeObserver = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        let samples = sink?.take() ?? []
        sink = nil
        return samples
    }
}

/// Collects converted samples from the audio thread and reports the input level about 30 times a second.
private final class RecordingSink: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Int16] = []
    private var full = false
    private var lastLevel = Date.distantPast
    private let maxFrames: Int
    private let converter: AVAudioConverter
    private let outFormat: AVAudioFormat
    private let level: (Float) -> Void
    private let limit: () -> Void

    init(maxFrames: Int, converter: AVAudioConverter, outFormat: AVAudioFormat,
         level: @escaping (Float) -> Void, limit: @escaping () -> Void) {
        self.maxFrames = maxFrames
        self.converter = converter
        self.outFormat = outFormat
        self.level = level
        self.limit = limit
        samples.reserveCapacity(min(maxFrames, 16_000 * 20))
    }

    func consume(_ buffer: AVAudioPCMBuffer) {
        reportLevel(buffer)
        let ratio = outFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let data = out.int16ChannelData else { return }
        let frames = Int(out.frameLength)
        lock.lock()
        let room = max(0, maxFrames - samples.count)
        samples.append(contentsOf: UnsafeBufferPointer(start: data[0], count: min(frames, room)))
        let reachedCap = !full && samples.count >= maxFrames
        if reachedCap { full = true }
        lock.unlock()
        if reachedCap { DispatchQueue.main.async { [limit] in limit() } }
    }

    func take() -> [Int16] {
        lock.lock()
        defer { lock.unlock() }
        let s = samples
        samples = []
        return s
    }

    /// RMS of the first channel, as 0–1 across roughly -55 to -10 dBFS.
    private func reportLevel(_ buffer: AVAudioPCMBuffer) {
        let now = Date()
        guard now.timeIntervalSince(lastLevel) >= 1.0 / 30, let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        lastLevel = now
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += ch[0][i] * ch[0][i] }
        let db = 20 * log10(max(sqrt(sum / Float(n)), 1e-6))
        let value = max(0, min(1, (db + 55) / 45))
        DispatchQueue.main.async { [level] in level(value) }
    }
}
