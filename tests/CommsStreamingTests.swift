import Foundation

// COMMS phase 2 in the turn: her reply spoken as it streams, the status line from tool calls, and cutting in.

let commsStreamingTests: [(String, () throws -> Void)] = [
    ("testStreamedReplySpeaksBeforeTheResult", testStreamedReplySpeaksBeforeTheResult),
    ("testPreambleAndStatusLine", testPreambleAndStatusLine),
    ("testQuestionWhileSpeakingStillShows", testQuestionWhileSpeakingStillShows),
    ("testStreamedSpeechErrorKeepsText", testStreamedSpeechErrorKeepsText),
    ("testMuteMidReplyStopsHer", testMuteMidReplyStopsHer),
    ("testHotkeyCutsInWhileSpeaking", testHotkeyCutsInWhileSpeaking),
    ("testHotkeyCutsInWhileWorking", testHotkeyCutsInWhileWorking),
    ("testTapWhileBusyStopsHer", testTapWhileBusyStopsHer),
    ("testTalkCutsIn", testTalkCutsIn),
    ("testNoCutInWhileAwaitingApproval", testNoCutInWhileAwaitingApproval),
    ("testCutInMidTranscription", testCutInMidTranscription),
    ("testResultNotStreamedIsStillSpoken", testResultNotStreamedIsStillSpoken),
    ("testFinishedBlockSpokenBeforeResult", testFinishedBlockSpokenBeforeResult),
]

private let slack = ToolCall(name: "mcp__claude_ai_Slack__slack_search_public_and_private", input: nil)

func testStreamedReplySpeaksBeforeTheResult() {
    onMain {
        let rig = CommsRig()
        rig.agent.hold = true
        rig.agent.streams = [.text("You have three meetings today, the first at nine."), .text(" Then")]
        rig.agent.turns = [turn("You have three meetings today, the first at nine. Then lunch.")]
        rig.talk()
        check(spin { rig.speech.spoken == ["You have three meetings today, the first at nine."] },
              "first sentence not spoken while she was still working: \(rig.speech.spoken)")
        check(rig.agent.calls.count == 1 && rig.player.enqueued == 1, "not played: \(rig.player.enqueued)")
        // The log follows the stream.
        check(rig.model.exchanges.last?.dax == "You have three meetings today, the first at nine. Then",
              "live line \(String(describing: rig.model.exchanges.last?.dax))")
        check(rig.model.state == .working, "audio ran out with the turn still going: \(rig.model.state)")
        rig.agent.stream(.text(" lunch."))
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.speech.spoken == ["You have three meetings today, the first at nine.", "Then lunch."], "spoken \(rig.speech.spoken)")
        check(rig.model.exchanges.last?.dax == "You have three meetings today, the first at nine. Then lunch.", "final line")
        check(rig.model.exchanges.last?.status == .done, "status \(String(describing: rig.model.exchanges.last?.status))")
    }
}

func testPreambleAndStatusLine() {
    onMain {
        let rig = CommsRig()
        rig.player.holdFinish = true
        rig.agent.hold = true
        rig.agent.streams = [.text("Let me check Slack"), .tools([slack])]
        rig.agent.turns = [turn("Sam wants the renewal numbers by Friday.")]
        rig.talk()
        // The tool call ends what she said before it: spoken now, not after the tool.
        check(spin { rig.speech.spoken == ["Let me check Slack"] }, "preamble \(rig.speech.spoken)")
        check(rig.model.activity == "SEARCHING SLACK…", "status \(String(describing: rig.model.activity))")
        check(spin { rig.model.state == .speaking }, "not speaking the preamble: \(rig.model.state)")
        // Her voice runs out while the tool runs: back to working, status kept.
        rig.player.playOut()
        check(spin { rig.model.state == .working }, "not back to working: \(rig.model.state)")
        check(rig.model.activity == "SEARCHING SLACK…", "status lost")
        check(rig.model.workingSince != nil, "working clock lost")
        // Her answer streams in: the status clears.
        rig.agent.stream(.text("\n\nSam wants the renewal numbers by Friday."))
        check(rig.model.activity == nil, "status kept after she started answering")
        check(rig.model.exchanges.last?.dax == "Let me check Slack\n\nSam wants the renewal numbers by Friday.", "line \(String(describing: rig.model.exchanges.last?.dax))")
        rig.agent.release()
        check(spin { rig.speech.spoken.count == 2 }, "answer not spoken: \(rig.speech.spoken)")
        check(rig.speech.spoken.last == "Sam wants the renewal numbers by Friday.", "spoken \(rig.speech.spoken)")
        check(spin { rig.model.state == .speaking }, "not speaking the answer: \(rig.model.state)")
        rig.player.playOut()
        check(spin { rig.model.state == .standby }, "didn't finish: \(rig.model.state)")
        check(rig.model.activity == nil, "status left at the end")
    }
}

func testQuestionWhileSpeakingStillShows() {
    onMain {
        let rig = CommsRig()
        rig.player.holdFinish = true
        rig.agent.streams = [.text("I'll write that down for you now."), .tools([ToolCall(name: "Write", input: nil)])]
        rig.agent.asks = [ask("r1")]
        rig.agent.hold = true
        rig.agent.turns = [turn("Written.")]
        rig.talk()
        check(spin { awaiting(rig.model)?.requestID == "r1" }, "question not shown: \(rig.model.state)")
        check(spin { rig.player.enqueued == 1 }, "preamble not played")
        // Her voice starting doesn't hide the question.
        spin(0.05) { false }
        check(awaiting(rig.model) != nil, "question replaced by \(rig.model.state)")
        rig.model.approve()
        check(rig.model.state == .speaking, "after approval while she talks: \(rig.model.state)")
        rig.player.playOut()
        check(spin { rig.model.state == .working }, "audio ran out mid-turn: \(rig.model.state)")
        rig.agent.stream(.text("\n\nWritten."))
        rig.agent.release()
        check(spin { rig.player.enqueued == 2 }, "answer not played")
        rig.player.playOut()
        check(spin { rig.model.state == .standby }, "didn't finish: \(rig.model.state)")
    }
}

func testStreamedSpeechErrorKeepsText() {
    onMain {
        let rig = CommsRig()
        rig.speech.speakError = MLXAudioError.offline
        rig.agent.streams = [.text("You have three meetings today, the first at nine."), .text(" Then lunch.")]
        rig.agent.turns = [turn("You have three meetings today, the first at nine. Then lunch.")]
        rig.talk()
        check(spin { if case .error = rig.model.state { return true }; return false }, "no error: \(rig.model.state)")
        if case .error(let p) = rig.model.state { check(p.title == "MLX-AUDIO OFFLINE", "problem \(p)") }
        check(rig.model.exchanges.last?.dax == "You have three meetings today, the first at nine. Then lunch.", "text lost")
    }
}

func testMuteMidReplyStopsHer() {
    onMain {
        let rig = CommsRig()
        rig.player.holdFinish = true
        rig.agent.hold = true
        rig.agent.streams = [.text("You have three meetings today, the first at nine."), .text(" Then")]
        rig.agent.turns = [turn("You have three meetings today, the first at nine. Then lunch with Sam at noon on the terrace.")]
        rig.talk()
        check(spin { rig.model.state == .speaking }, "not speaking: \(rig.model.state)")
        let stops = rig.player.stopped
        rig.model.muted = true
        check(rig.player.stopped > stops, "her voice kept going")
        check(spin { rig.model.state == .working }, "after mute: \(rig.model.state)")
        rig.agent.stream(.text(" lunch with Sam at noon on the terrace."))
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "turn didn't finish: \(rig.model.state)")
        check(rig.speech.spoken.count == 1, "spoke while muted: \(rig.speech.spoken)")
        check(rig.model.exchanges.last?.dax?.hasSuffix("on the terrace.") == true, "text stopped with the voice")
    }
}

func testHotkeyCutsInWhileSpeaking() {
    onMain {
        let rig = CommsRig()
        rig.player.holdFinish = true
        rig.agent.turns = [turn("You have three meetings today, the first at nine with the platform team.")]
        rig.talk()
        check(spin { rig.model.state == .speaking }, "not speaking: \(rig.model.state)")
        let stops = rig.player.stopped
        let started = rig.recorder.started
        rig.model.hotkeyPressed()
        check(rig.player.stopped > stops, "her voice wasn't cut off")
        check(rig.model.state == .listening && rig.recorder.started == started + 1, "not listening: \(rig.model.state)")
        check(rig.model.exchanges.first?.status == .done, "answered turn \(String(describing: rig.model.exchanges.first?.status))")
        // Spotify stays paused through the cut-in.
        check(rig.focus == [true], "focus \(rig.focus)")
        rig.clock.value = rig.clock.value.addingTimeInterval(2)
        rig.model.hotkeyReleased()
        check(spin { rig.agent.calls.count == 2 }, "cut-in didn't send")
        rig.player.holdFinish = false
        rig.player.playOut()
        check(spin { rig.model.state == .standby }, "second turn: \(rig.model.state)")
    }
}

func testHotkeyCutsInWhileWorking() {
    onMain {
        let rig = CommsRig()
        rig.agent.hang = true
        rig.agent.streams = [.tools([slack])]
        rig.talk()
        check(spin { rig.model.state == .working && rig.model.activity != nil }, "not working: \(rig.model.state)")
        rig.model.hotkeyPressed()
        check(rig.agent.cancelled, "claude not cancelled")
        check(rig.model.state == .listening, "not listening: \(rig.model.state)")
        check(rig.model.activity == nil && rig.model.workingSince == nil, "old turn's status left")
        check(rig.model.exchanges.first?.status == .ended, "cut turn \(String(describing: rig.model.exchanges.first?.status))")
        // The old turn's end changes nothing.
        spin(0.1) { false }
        check(rig.model.state == .listening, "old turn came back: \(rig.model.state)")
        rig.model.close()
    }
}

func testTapWhileBusyStopsHer() {
    onMain {
        let rig = CommsRig()
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "not working")
        rig.model.hotkeyPressed()
        rig.clock.value = rig.clock.value.addingTimeInterval(0.1)
        rig.model.hotkeyReleased()
        check(rig.agent.cancelled && rig.model.state == .standby, "tap: \(rig.model.state)")
        check(rig.agent.calls.count == 1, "a tap started a turn")
        check(rig.focus.last == false, "Spotify left paused: \(rig.focus)")
    }
}

func testTalkCutsIn() {
    onMain {
        let rig = CommsRig()
        rig.agent.hang = true
        rig.talk()
        check(spin { rig.model.state == .working }, "not working")
        check(rig.model.canTalk, "TALK disabled while she works")
        rig.model.toggle()
        check(rig.agent.cancelled && rig.model.state == .listening, "TALK didn't cut in: \(rig.model.state)")
        rig.agent.hang = false
        rig.model.toggle()
        check(spin { rig.agent.calls.count == 2 && rig.model.state == .standby }, "second click didn't send: \(rig.model.state)")
    }
}

func testNoCutInWhileAwaitingApproval() {
    onMain {
        let rig = CommsRig()
        rig.agent.asks = [ask("r1")]
        rig.talk()
        check(spin { awaiting(rig.model) != nil }, "not awaiting")
        check(!rig.model.canTalk, "TALK enabled while a question waits")
        rig.model.hotkeyPressed()
        check(awaiting(rig.model) != nil && rig.recorder.started == 1, "hotkey cut in on a question: \(rig.model.state)")
        rig.model.hotkeyReleased()
        check(rig.agent.answers.isEmpty, "question answered by the hotkey")
        rig.model.deny()
        check(spin { rig.model.state == .standby }, "didn't finish: \(rig.model.state)")
    }
}

func testCutInMidTranscription() {
    onMain {
        let rig = CommsRig()
        rig.talk()
        check(rig.model.state == .transcribing, "not transcribing: \(rig.model.state)")
        rig.model.toggle()
        check(rig.model.state == .listening, "TALK while transcribing: \(rig.model.state)")
        spin(0.1) { false }
        check(rig.model.state == .listening && rig.agent.calls.isEmpty, "first recording went on to Claude: \(rig.model.state)")
        rig.model.close()
    }
}

func testResultNotStreamedIsStillSpoken() {
    onMain {
        // Only the words before the tool streamed: the answer in the result is said and shown anyway.
        let rig = CommsRig()
        rig.agent.streams = [.text("Let me look that up for you."), .tools([slack])]
        rig.agent.turns = [turn("Sam wants the renewal numbers by Friday.")]
        rig.talk()
        check(spin { rig.model.state == .standby }, "didn't finish: \(rig.model.state)")
        check(rig.speech.spoken == ["Let me look that up for you.", "Sam wants the renewal numbers by Friday."], "spoken \(rig.speech.spoken)")
        check(rig.model.exchanges.last?.dax == "Let me look that up for you.\n\nSam wants the renewal numbers by Friday.",
              "line \(String(describing: rig.model.exchanges.last?.dax))")
    }
}

func testFinishedBlockSpokenBeforeResult() {
    onMain {
        // Claude Code says her text block is complete a second or so before the result: the last sentence goes then.
        let rig = CommsRig()
        rig.agent.hold = true
        rig.agent.streams = [.text("Hello, Josh. Good to hear you, what are we working on?")]
        rig.agent.turns = [turn("Hello, Josh. Good to hear you, what are we working on?")]
        rig.talk()
        spin(0.05) { false }
        check(rig.speech.spoken.isEmpty, "spoke a sentence that might not be over")
        rig.agent.stream(.textDone)
        check(spin { rig.speech.spoken == ["Hello, Josh. Good to hear you, what are we working on?"] }, "block not spoken at its end: \(rig.speech.spoken)")
        rig.agent.release()
        check(spin { rig.model.state == .standby }, "didn't finish: \(rig.model.state)")
        check(rig.speech.spoken.count == 1, "spoken twice: \(rig.speech.spoken)")
    }
}
