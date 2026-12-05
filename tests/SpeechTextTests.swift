import Foundation

let speechTextTests: [(String, () throws -> Void)] = [
    ("testMarkdownStripped", testMarkdownStripped),
    ("testLinksAndURLs", testLinksAndURLs),
    ("testChunksAtSentences", testChunksAtSentences),
    ("testChunksNeverExceedCap", testChunksNeverExceedCap),
    ("testChunksOneSentenceEach", testChunksOneSentenceEach),
]

func testMarkdownStripped() {
    check(SpeechText.plain("You have **three** meetings and `one` conflict.") == "You have three meetings and one conflict.", "bold and code")
    check(SpeechText.plain("## Today\n- Standup at nine\n- Acme call at eleven\n1. Review the RFC")
          == "Today. Standup at nine. Acme call at eleven. Review the RFC.", "headings and lists: \(SpeechText.plain("## Today\n- Standup at nine\n- Acme call at eleven\n1. Review the RFC"))")
    check(SpeechText.plain("Here it is:\n```swift\nlet x = 1\n```\nDone.") == "Here it is: Done.", "code block: \(SpeechText.plain("Here it is:\n```swift\nlet x = 1\n```\nDone."))")
    check(SpeechText.plain("snake_case_names stay *as is*, __mostly__.") == "snake_case_names stay as is, mostly.", "emphasis vs underscores: \(SpeechText.plain("snake_case_names stay *as is*, __mostly__."))")
    check(SpeechText.plain("| a | b |\n|---|---|\n| 1 | 2 |\nThat's the table.") == "That's the table.", "tables dropped: \(SpeechText.plain("| a | b |\n|---|---|\n| 1 | 2 |\nThat's the table."))")
    check(SpeechText.plain("  \n\n  ") == "", "blank")
}

func testLinksAndURLs() {
    check(SpeechText.plain("See [the Fleet docs](https://fleetdm.com/docs) for more.") == "See the Fleet docs for more.", "markdown link")
    check(SpeechText.plain("It's at https://github.com/kc9wwh/ready-room/issues/4 now.") == "It's at a link now.", "bare URL: \(SpeechText.plain("It's at https://github.com/kc9wwh/ready-room/issues/4 now."))")
}

func testChunksAtSentences() {
    check(SpeechText.chunks("") == [], "empty")
    check(SpeechText.chunks("One. Two? Three!") == ["One. Two? Three!"], "short sentences packed together")
    let a = String(repeating: "word ", count: 30).trimmingCharacters(in: .whitespaces) + "."  // 149 chars
    let b = "Then " + String(repeating: "more ", count: 25).trimmingCharacters(in: .whitespaces) + "."
    let c = SpeechText.chunks("\(a) \(b)")
    check(c == [a, b], "split at the sentence end: \(c.map(\.count))")
    // Abbreviations and decimals don't end sentences.
    let s = SpeechText.sentences("Use e.g. version 3.5 instead. Ask Dr. Crusher at 9 a.m. tomorrow! Then go...  Really?")
    check(s == ["Use e.g. version 3.5 instead.", "Ask Dr. Crusher at 9 a.m. tomorrow!", "Then go...", "Really?"], "sentences: \(s)")
}

func testChunksNeverExceedCap() {
    let long = String(repeating: "alpha beta gamma, ", count: 40) + "end"
    let chunks = SpeechText.chunks(long, max: 250)
    check(chunks.count > 1 && chunks.allSatisfy { $0.count <= 250 && !$0.isEmpty }, "chunk sizes \(chunks.map(\.count))")
    check(chunks.joined(separator: " ").split(separator: " ").count == long.split(separator: " ").count, "words lost or added")
    let noSpaces = String(repeating: "x", count: 600)
    check(SpeechText.chunks(noSpaces, max: 250).allSatisfy { $0.count <= 250 }, "unbroken text over the cap")
}

func testChunksOneSentenceEach() {
    // Her first sentence plays while the next is synthesized, so it isn't held back for the whole reply.
    let reply = "It's 41 degrees and overcast right now. The high today is 45, with a slight chance of rain this evening."
    let c = SpeechText.chunks(reply)
    check(c == ["It's 41 degrees and overcast right now.", "The high today is 45, with a slight chance of rain this evening."], "chunks \(c)")
    // A sentence of a word or two is joined to the next, so no chunk is that short.
    let short = SpeechText.chunks("Sure thing. It's 41 degrees and overcast right now. Bring a coat if you head out.")
    check(short == ["Sure thing. It's 41 degrees and overcast right now.", "Bring a coat if you head out."], "short sentence \(short)")
}
