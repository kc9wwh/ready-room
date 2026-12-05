import AVFoundation

/// Her reply arrives as WAV chunks; the player's engine keeps the first chunk's rate, and any chunk at
/// another rate is converted to it, so a change mid-reply never cuts off what's already queued.
enum AudioResample {
    /// Mono float samples as a buffer at `rate`; nil when there are none.
    static func buffer(_ samples: [Float], rate: Double) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    /// `input` at `format`'s rate: the same buffer if it already is, nil if it can't be converted.
    static func convert(_ input: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if input.format.sampleRate == format.sampleRate && input.format.channelCount == format.channelCount { return input }
        guard let converter = AVAudioConverter(from: input.format, to: format) else { return nil }
        let ratio = format.sampleRate / input.format.sampleRate
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(input.frameLength) * ratio) + 64) else {
            return nil
        }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, state in
            // One chunk, then end of stream, so the converter flushes its tail into `out`.
            if fed {
                state.pointee = .endOfStream
                return nil
            }
            fed = true
            state.pointee = .haveData
            return input
        }
        guard status != .error, error == nil, out.frameLength > 0 else { return nil }
        return out
    }
}
