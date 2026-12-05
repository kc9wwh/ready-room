import Foundation

let sentenceStreamTests: [(String, () throws -> Void)] = [
    ("testStreamMatchesWholeReply", testStreamMatchesWholeReply),
    ("testStreamSpeaksFirstSentenceEarly", testStreamSpeaksFirstSentenceEarly),
    ("testStreamHoldsShortSentence", testStreamHoldsShortSentence),
    ("testStreamFlushStartsNewSegment", testStreamFlushStartsNewSegment),
    ("testStreamSkipsCode", testStreamSkipsCode),
    ("testStreamDoesNotSplitEarly", testStreamDoesNotSplitEarly),
    ("testStreamFixtureDeltas", testStreamFixtureDeltas),
]

private let replies = [
    "Hello, Josh. Good to hear you, what are we working on?",
    "You have three meetings today, the first at nine with the platform team. Then lunch with Sam at noon. Nothing after four.",
    "Three things are waiting:\n\n- Call the vendor back about the renewal\n- Review **Alex's** PR on `fleetd`\n- Lunch\n\nWant me to start with the vendor?",
    "## Summary\nThe build is green. See [the run](https://github.com/kc9wwh/ready-room/actions) for details, e.g. timings. It took 3.5 minutes!",
    "Here's what I ran:\n```bash\nls -la ~/repos\n```\nEverything is where you left it, and the dax folder is clean. Anything else?",
    "Sure.",
    "",
    String(repeating: "This sentence keeps going and going, with commas, so the voice clone has to split it somewhere sensible ", count: 4) + "and then it ends.",
]

/// Feeds `text` in pieces of the given sizes, cycling, then flushes; returns every chunk in order.
private func streamed(_ text: String, sizes: [Int]) -> [String] {
    var s = SentenceStream()
    var out: [String] = []
    var rest = Substring(text)
    var i = 0
    while !rest.isEmpty {
        let n = sizes[i % sizes.count]
        out += s.append(String(rest.prefix(n)))
        rest = rest.dropFirst(n)
        i += 1
    }
    return out + s.flush()
}

func testStreamMatchesWholeReply() {
    for reply in replies {
        let whole = SpeechText.chunks(SpeechText.plain(reply))
        for sizes in [[1], [3], [7, 2, 11], [1000]] {
            let got = streamed(reply, sizes: sizes)
            check(got == whole, "sizes \(sizes) for \(reply.prefix(30))…:\n  got  \(got)\n  want \(whole)")
        }
    }
}

func testStreamSpeaksFirstSentenceEarly() {
    var s = SentenceStream()
    check(s.append("You have three meetings today, the first at nine.").isEmpty, "spoke a sentence that might not be over")
    // The next sentence starting is what ends the first.
    check(s.append(" T") == ["You have three meetings today, the first at nine."], "first sentence held back")
    check(s.append("hen lunch with Sam at noon.").isEmpty, "second spoken before it ended")
    check(s.flush() == ["Then lunch with Sam at noon."], "rest")
}

func testStreamHoldsShortSentence() {
    // Under 24 characters is joined to the next, as SpeechText.chunks does.
    var s = SentenceStream()
    check(s.append("On it. Checking your calendar for the rest of the week").isEmpty, "short sentence spoken alone")
    // "Done." starting ends the second sentence, and the joined chunk goes out.
    check(s.append(". Done.") == ["On it. Checking your calendar for the rest of the week."], "joined chunk held back")
    check(s.flush() == ["Done."], "flush")
}

func testStreamFlushStartsNewSegment() {
    // A tool call ends what she said before it, even without a period.
    var s = SentenceStream()
    _ = s.append("Let me check Slack")
    check(s.flush() == ["Let me check Slack"], "preamble not flushed")
    check(s.flush().isEmpty, "flushed twice")
    check(s.append("Sam asked about the renewal at ten. ").isEmpty, "held at the end")
    check(s.append("Nothing urgent.") == ["Sam asked about the renewal at ten."], "new segment didn't stream")
    check(s.flush() == ["Nothing urgent."], "rest of the second segment")
}

func testStreamSkipsCode() {
    var s = SentenceStream()
    var out = s.append("Here's what I ran:\n```bash\nls -la ~/repos")
    out += s.append(" && echo. Done. More. Words here.\n")
    check(out.isEmpty, "spoke from inside an open code fence: \(out)")
    out += s.append("```\nAll clean. Anything else you need?")
    out += s.flush()
    check(!out.joined().contains("-la") && !out.joined().contains("echo"), "code read aloud: \(out)")
    check(out.joined(separator: " ").contains("All clean."), "text after the fence lost: \(out)")
}

func testStreamDoesNotSplitEarly() {
    for text in ["Ask Dr. Smith about the results from last week before Friday. Then call.",
                 "It's 3.5 degrees warmer than yesterday at this time of day. And windy.",
                 "Bring snacks, e.g. chips and salsa for the whole team meeting. Thanks."] {
        let got = streamed(text, sizes: [1])
        check(got.count == 2 && got.first?.hasSuffix(". Then call.") == false, "split early: \(got)")
        check(got == SpeechText.chunks(SpeechText.plain(text)), "differs from whole: \(got)")
    }
}

func testStreamFixtureDeltas() throws {
    // The text deltas of a real `claude -p` reply, in the pieces it streamed them.
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("fixtures/claude-denied.jsonl")
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    var s = SentenceStream()
    var out: [String] = []
    var text = ""
    for line in lines {
        guard case .textDelta(let d)? = ClaudeEvent.decode(Data(line.utf8)) else { continue }
        text += d
        out += s.append(d)
    }
    check(!out.isEmpty, "nothing spoken before the end of the reply")
    check(out + s.flush() == SpeechText.chunks(SpeechText.plain(text)), "chunks differ: \(out)")
}
