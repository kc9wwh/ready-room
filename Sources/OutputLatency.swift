import CoreAudio
import Foundation

/// How long after the Mac renders audio the speaker actually plays it. AVAudioEngine reports 0 for an
/// AirPlay speaker, which buffers about two seconds, so her last words were still in the speaker when
/// COMMS let go and Spotify came back. Core Audio's own figures include that buffering.
enum OutputLatency {
    /// Added to what the device reports, for the speaker to play out what reached it.
    static let margin: TimeInterval = 0.5
    /// No driver's figure is trusted past this.
    static let maximum: TimeInterval = 5

    /// Core Audio's latency figures, in frames, as seconds: device latency, safety offset, IO buffer and
    /// the output stream's latency (where AirPlay reports its buffering). 0 without a usable rate.
    static func seconds(device: UInt32, safety: UInt32, buffer: UInt32, stream: UInt32, rate: Double) -> TimeInterval {
        guard rate > 0 else { return 0 }
        let frames = Double(device) + Double(safety) + Double(buffer) + Double(stream)
        return min(maximum, frames / rate)
    }

    /// The default output device's latency now; 0 if Core Audio won't say.
    static func current() -> TimeInterval {
        var device = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                   kAudioObjectPropertyScopeGlobal, &device), device != 0 else { return 0 }
        var rate = Float64(0)
        var latency = UInt32(0), safety = UInt32(0), buffer = UInt32(0)
        guard read(device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, &rate) else { return 0 }
        _ = read(device, kAudioDevicePropertyLatency, kAudioObjectPropertyScopeOutput, &latency)
        _ = read(device, kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeOutput, &safety)
        _ = read(device, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal, &buffer)
        return seconds(device: latency, safety: safety, buffer: buffer, stream: streamLatency(device), rate: rate)
    }

    /// The first output stream's latency, in frames.
    private static func streamLatency(_ device: AudioObjectID) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size >= MemoryLayout<AudioStreamID>.size else {
            return 0
        }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr, let first = streams.first else { return 0 }
        var frames = UInt32(0)
        return read(first, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal, &frames) ? frames : 0
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope, _ value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutableBytes(of: &value) { bytes in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, bytes.baseAddress!) == noErr
        }
    }
}
