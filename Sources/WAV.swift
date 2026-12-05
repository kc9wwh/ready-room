import Foundation

/// Mono samples from -1 to 1.
struct PCMAudio: Equatable {
    let sampleRate: Double
    let samples: [Float]
}

/// Just enough RIFF/WAVE for COMMS: writing the mic's 16-bit mono recording for upload, and reading the
/// speech server's reply (16-bit PCM, or 32-bit float or int) into mono samples for playback.
enum WAV {
    static func encode(pcm16 samples: [Int16], sampleRate: Int) -> Data {
        let dataSize = UInt32(samples.count * 2)
        var d = Data(capacity: 44 + samples.count * 2)
        // One piece per statement: a long chain of `+` takes older compilers too long to type-check.
        let header: [Data] = [
            Data("RIFF".utf8), le32(36 + dataSize), Data("WAVE".utf8),
            Data("fmt ".utf8), le32(16), le16(1), le16(1), le32(UInt32(sampleRate)), le32(UInt32(sampleRate * 2)), le16(2), le16(16),
            Data("data".utf8), le32(dataSize),
        ]
        header.forEach { d.append($0) }
        samples.withUnsafeBufferPointer { buf in
            for s in buf { d += le16(UInt16(bitPattern: s)) }
        }
        return d
    }

    /// nil for anything that isn't a PCM or float WAV it can read.
    static func decode(_ data: Data) -> PCMAudio? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, Array(bytes[0..<4]) == Array("RIFF".utf8), Array(bytes[8..<12]) == Array("WAVE".utf8) else { return nil }
        var format = 0, channels = 0, rate = 0, bits = 0
        var at = 12
        while at + 8 <= bytes.count {
            let id = String(decoding: bytes[at..<(at + 4)], as: UTF8.self)
            let size = Int(u32(bytes, at + 4))
            let body = at + 8
            if id == "fmt ", body + 16 <= bytes.count {
                format = Int(u16(bytes, body))
                channels = Int(u16(bytes, body + 2))
                rate = Int(u32(bytes, body + 4))
                bits = Int(u16(bytes, body + 14))
                // WAVE_FORMAT_EXTENSIBLE carries the real format in its subformat GUID's first two bytes.
                if format == 0xFFFE, body + 26 <= bytes.count { format = Int(u16(bytes, body + 24)) }
            } else if id == "data" {
                guard channels > 0, rate > 0 else { return nil }
                // Streamed WAVs may say 0 or 0xFFFFFFFF; read what's there.
                let end = size == 0 || body + size > bytes.count ? bytes.count : body + size
                return samples(bytes, from: body, to: end, format: format, bits: bits, channels: channels).map {
                    PCMAudio(sampleRate: Double(rate), samples: $0)
                }
            }
            at = body + size + (size & 1)
        }
        return nil
    }

    private static func samples(_ b: [UInt8], from: Int, to: Int, format: Int, bits: Int, channels: Int) -> [Float]? {
        let width = bits / 8
        guard width > 0 else { return nil }
        let frames = (to - from) / (width * channels)
        let read: (Int) -> Float
        switch (format, bits) {
        case (1, 16): read = { Float(Int16(bitPattern: u16(b, $0))) / 32768 }
        case (1, 32): read = { Float(Int32(bitPattern: u32(b, $0))) / 2_147_483_648 }
        case (3, 32): read = { Float(bitPattern: u32(b, $0)) }
        default: return nil
        }
        var out = [Float](repeating: 0, count: frames)
        for f in 0..<frames {
            var sum: Float = 0
            for c in 0..<channels { sum += read(from + (f * channels + c) * width) }
            out[f] = sum / Float(channels)
        }
        return out
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
    private static func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private static func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
}
