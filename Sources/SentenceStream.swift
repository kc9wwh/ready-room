import Foundation

/// Her reply as it streams from `claude -p`, cut into what the voice should say as soon as each piece is
/// ready: a sentence is spoken once the next one has started, so "Dr." or "3." at the end of a delta can't end
/// one early. The cuts and the markdown stripping are SpeechText's, so the chunks match what the whole reply
/// would give. `flush()` ends a segment: her words before a tool call, or the end of the reply.
struct SentenceStream {
    /// This segment's text so far, markdown and all.
    private var raw = ""
    /// How many of this segment's sentences have gone to the joiner.
    private var taken = 0
    private var joiner = SpeechText.ChunkJoiner()

    /// The chunks this delta completes; usually none.
    mutating func append(_ delta: String) -> [String] {
        guard !delta.isEmpty else { return [] }
        raw += delta
        let all = sentences()
        // The last sentence may still be growing.
        guard all.count - 1 > taken else { return [] }
        let ready = all[taken..<(all.count - 1)]
        taken = all.count - 1
        return ready.flatMap { joiner.add($0) }
    }

    /// Everything not yet spoken, then a fresh segment.
    mutating func flush() -> [String] {
        let all = sentences()
        var out = all.dropFirst(taken).flatMap { joiner.add($0) }
        if let last = joiner.finish() { out.append(last) }
        raw = ""
        taken = 0
        return out
    }

    private func sentences() -> [String] {
        SpeechText.sentences(SpeechText.plain(raw))
    }
}
