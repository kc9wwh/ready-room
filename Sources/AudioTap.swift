import AudioToolbox
import CoreAudio
import Foundation

// Spotify doesn't share its audio, so the AUDIO section's analyzer listens through a Core Audio process tap
// (macOS 14.2+): a private, unmuted copy of Spotify's output only, never the microphone or other apps.
// macOS asks once whether Ready Room may record system audio (Privacy & Security › Screen & System Audio
// Recording) and shows its recording indicator while the tap runs, which is only while Spotify is playing.

enum AudioTapError: Error, Equatable {
    case noSpotifyAudio          // Spotify has no audio process yet (it hasn't played anything since launch)
    case coreAudio(String, OSStatus)
}

/// Mono samples from Spotify, delivered on the tap's own queue.
@available(macOS 14.2, *)
final class SpotifyAudioTap {
    typealias Handler = (UnsafeBufferPointer<Float>, Double) -> Void

    private let queue = DispatchQueue(label: "ready-room.audio-tap", qos: .userInteractive)
    private let handler: Handler
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var sampleRate: Double = 48_000
    private var mono: [Float] = []

    init(handler: @escaping Handler) throws {
        self.handler = handler
        do {
            try start()
        } catch {
            stop()
            throw error
        }
    }

    deinit { stop() }

    private func start() throws {
        let processes = Self.spotifyProcesses()
        guard !processes.isEmpty else { throw AudioTapError.noSpotifyAudio }

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        try check("create tap", AudioHardwareCreateProcessTap(description, &tapID))

        var format = AudioStreamBasicDescription()
        try check("read tap format", CoreAudioProperty.read(tapID, kAudioTapPropertyFormat, into: &format))
        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : sampleRate

        var outputDevice = AudioObjectID(kAudioObjectUnknown)
        try check("find output device", CoreAudioProperty.read(AudioObjectID(kAudioObjectSystemObject),
                                                              kAudioHardwarePropertyDefaultSystemOutputDevice, into: &outputDevice))
        guard let outputUID = CoreAudioProperty.string(outputDevice, kAudioDevicePropertyDeviceUID) else {
            throw AudioTapError.coreAudio("read output device UID", -1)
        }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ready Room Analyzer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        try check("create aggregate device", AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID))

        try check("create IO proc", AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, _, _, _ in
            self?.consume(input)
        })
        try check("start device", AudioDeviceStart(aggregateID, procID))
    }

    /// Tears everything down in reverse order; safe to call more than once.
    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Mixes the tap's Float32 channels (interleaved or not) down to mono and hands them over.
    private func consume(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, first.mDataByteSize > 0 else { return }
        let channelsPerBuffer = max(1, Int(first.mNumberChannels))
        let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * channelsPerBuffer)
        let totalChannels = Float(buffers.reduce(0) { $0 + max(1, Int($1.mNumberChannels)) })
        guard frames > 0 else { return }

        if mono.count != frames { mono = [Float](repeating: 0, count: frames) }
        for i in 0..<frames { mono[i] = 0 }
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let channels = max(1, Int(buffer.mNumberChannels))
            let available = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            for frame in 0..<min(frames, available) {
                for c in 0..<channels { mono[frame] += data[frame * channels + c] }
            }
        }
        let rate = sampleRate
        mono.withUnsafeMutableBufferPointer { samples in
            for i in samples.indices { samples[i] /= totalChannels }
            handler(UnsafeBufferPointer(samples), rate)
        }
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw AudioTapError.coreAudio(step, status) }
    }

    /// Spotify's audio objects: the app and any helper whose bundle ID starts with Spotify's.
    static func spotifyProcesses() -> [AudioObjectID] {
        CoreAudioProperty.objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
            .filter { CoreAudioProperty.string($0, kAudioProcessPropertyBundleID)?.hasPrefix(SpotifyClient.bundleID) == true }
    }
}

/// Thin wrappers over AudioObjectGetPropertyData for the global scope.
enum CoreAudioProperty {
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout T) -> OSStatus {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutableBytes(of: &value) { AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0.baseAddress!) }
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?
        guard read(object, selector, into: &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }
}
