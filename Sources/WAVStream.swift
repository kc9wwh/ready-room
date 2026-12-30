import Foundation

/// Cuts a response that is several WAVs back to back into each WAV, as soon as all of it has arrived.
/// mlx-audio streams speech this way: every piece has its own header, with its own size and sample rate.
struct WAVStream {
    private static let headerSize = 12
    private var buffer = Data()

    /// The WAVs these bytes complete; often none.
    mutating func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var out: [Data] = []
        while let size = nextSize(), buffer.count >= size {
            out.append(Data(buffer.prefix(size)))
            buffer = Data(buffer.dropFirst(size))
        }
        return out
    }

    /// What's left at the end: a WAV whose header didn't give its size, or something that isn't one.
    mutating func finish() -> Data? {
        defer { buffer = Data() }
        return buffer.isEmpty ? nil : buffer
    }

    /// The whole size of the WAV at the front; nil until its header is in, or when that doesn't say.
    private func nextSize() -> Int? {
        guard buffer.count >= Self.headerSize, buffer.prefix(4) == Data("RIFF".utf8) else { return nil }
        let size = buffer.dropFirst(4).prefix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard size > 4, size != .max else { return nil }
        return Int(size) + 8
    }
}
