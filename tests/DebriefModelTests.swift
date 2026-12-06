import Foundation

let debriefModelTests: [(String, () throws -> Void)] = [
    ("testOpenAcknowledgesAndWatches", testOpenAcknowledgesAndWatches),
    ("testTalkSendsWordsAndSpeaksAnswer", testTalkSendsWordsAndSpeaksAnswer),
    ("testResultBlockIsNeverSpoken", testResultBlockIsNeverSpoken),
    ("testVoiceStopsAtFirstTool", testVoiceStopsAtFirstTool),
    ("testReportSpokenWhenDisplayOpen", testReportSpokenWhenDisplayOpen),
    ("testReportSilentWhenClosedOrBusy", testReportSilentWhenClosedOrBusy),
    ("testCutInStopsAnswer", testCutInStopsAnswer),
    ("testTalkOffDuringChange", testTalkOffDuringChange),
    ("testYieldStopsAnswerButNotChange", testYieldStopsAnswerButNotChange),
    ("testHotkeyHoldTalksToLeader", testHotkeyHoldTalksToLeader),
    ("testClosingCardClosesDisplay", testClosingCardClosesDisplay),
    ("testOpenOnlyFinishedOrTalking", testOpenOnlyFinishedOrTalking),
    ("testNoSessionCantTalk", testNoSessionCantTalk),
    ("testTalkToAnotherCardWhileOneChanges", testTalkToAnotherCardWhileOneChanges),
    ("testAnswerAfterToolIsSpokenWhenDisplayOpen", testAnswerAfterToolIsSpokenWhenDisplayOpen),
    ("testReportSpokenWhenPreambleStillPlayingAtEnd", testReportSpokenWhenPreambleStillPlayingAtEnd),
    ("testCloseKeepsDisplayedIDUntilHidden", testCloseKeepsDisplayedIDUntilHidden),
]

@MainActor
private struct DebriefRig {
    let missions: MissionRig
    let speech = FakeSpeech()
    let leaderSpeech = FakeSpeech()
    let recorder = FakeRecorder()
    let player = FakePlayer()
    let otherBusy = Box(false)
    let turnStarts = Box(0)
    let focus = Box<[Bool]>([])
    let clock = Box(at(2026, 12, 5, 10))
    let debrief: DebriefModel

    init(preload: [AwayMission] = [sampleMission("M1", .done)]) {
        missions = MissionRig(preload: MissionFile(nextNumber: preload.count + 1, missions: preload))
        let busy = otherBusy
        let starts = turnStarts
        let f = focus
        let c = clock
        let ls = leaderSpeech
        debrief = DebriefModel(missions: missions.control, speech: speech, voiceFor: { _ in ls },
                               recorder: recorder, player: player, otherVoiceBusy: { busy.value },
                               now: { c.value })
        debrief.onTurnStarts = { starts.value += 1 }
        debrief.onAudioFocus = { f.value.append($0) }
    }

    func ask(_ words: String) {
        speech.transcript = words
        debrief.toggle()
        debrief.toggle()
    }
}

func testOpenAcknowledgesAndWatches() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        check(rig.debrief.openID == "M1"
              && rig.missions.mission("M1")?.seen == true
              && rig.missions.control.watching == "M1", "open state")
    }
}

func testTalkSendsWordsAndSpeaksAnswer() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        rig.ask("Is the label right?")
        check(spin { rig.missions.agent.calls.count == 1 }, "talk call")
        check(rig.turnStarts.value == 1, "turnStarts \(rig.turnStarts.value)")
        if case .talk = rig.missions.agent.calls[0].mode {} else {
            check(false, "mode \(rig.missions.agent.calls[0].mode)")
        }
        rig.missions.agent.stream("M1", .text("Yes. Pylon lists them as customer-sanchez."))
        rig.missions.agent.finish("M1", turn("Yes. Pylon lists them as customer-sanchez."))
        check(spin { rig.debrief.state == .standby && !rig.leaderSpeech.spoken.isEmpty }, "didn't speak and settle")
        check(rig.leaderSpeech.spoken.joined(separator: " ").contains("customer-sanchez"), "leader spoken \(rig.leaderSpeech.spoken)")
        check(rig.speech.spoken.isEmpty, "dax speech used \(rig.speech.spoken)")
        check(rig.focus.value == [true, false], "focus \(rig.focus.value)")
    }
}

func testResultBlockIsNeverSpoken() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        rig.ask("Fix it")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        let reply = "Fixed.\n\n```mission-result\n{\"summary\":\"New summary\",\"links\":[],\"assumptions\":[]}\n```"
        rig.missions.agent.stream("M1", .text("Fixed.\n\n"))
        rig.missions.agent.stream("M1", .text("```mission-result\n{\"summary\":\"New summary\",\"links\":[],\"assumptions\":[]}\n```"))
        check(!rig.debrief.liveReply.contains("```") && !rig.debrief.liveReply.contains("summary"), "liveReply \(rig.debrief.liveReply)")
        rig.missions.agent.finish("M1", turn(reply))
        check(spin { rig.debrief.state == .standby }, "standby")
        let spoken = rig.leaderSpeech.spoken.joined(separator: " ")
        check(!spoken.contains("```") && !spoken.contains("summary"), "spoken \(spoken)")
    }
}

func testVoiceStopsAtFirstTool() {
    onMain {
        let rig = DebriefRig()
        defer { rig.missions.agent.drain() }
        rig.debrief.open(id: "M1")
        rig.ask("Fix the label")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .text("I'll fix the label."))
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        rig.missions.agent.stream("M1", .text("Editing the draft now."))
        check(spin { rig.debrief.state == .working && !rig.leaderSpeech.spoken.isEmpty }, "state \(rig.debrief.state)")
        let spoken = rig.leaderSpeech.spoken.joined(separator: " ")
        check(spoken.contains("I'll fix the label.") && !spoken.contains("Editing"), "spoken \(spoken)")
    }
}

func testReportSpokenWhenDisplayOpen() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        rig.ask("Fix the label")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .text("I'll fix the label."))
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        rig.missions.agent.stream("M1", .text("Done. The label's fixed."))
        let full = "I'll fix the label.\n\nDone. The label's fixed.\n```mission-result\n{\"summary\":\"Updated\",\"links\":[],\"assumptions\":[]}\n```"
        rig.missions.agent.finish("M1", turn(full))
        check(spin { rig.debrief.state == .standby && rig.leaderSpeech.spoken.contains { $0.contains("Done. The label's fixed.") } },
              "spoken \(rig.leaderSpeech.spoken)")
    }
}

func testReportSilentWhenClosedOrBusy() {
    onMain {
        // Case 1: display closed before finish
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        rig.ask("Fix the label")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        rig.debrief.close()
        rig.missions.agent.stream("M1", .text("Done. Fixed."))
        rig.missions.agent.finish("M1", turn("Done. Fixed.\n```mission-result\n{\"summary\":\"S\",\"links\":[],\"assumptions\":[]}\n```"))
        check(spin { rig.missions.status("M1") == .done }, "done")
        rig.missions.settle()
        check(rig.leaderSpeech.spoken.isEmpty, "spoken while closed: \(rig.leaderSpeech.spoken)")
        check(rig.missions.mission("M1")?.seen == false, "closed case should leave M1 unseen")

        // Case 2: other voice busy
        let rig2 = DebriefRig()
        rig2.debrief.open(id: "M1")
        rig2.ask("Fix the label")
        check(spin { rig2.missions.agent.calls.count == 1 }, "call2")
        rig2.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        rig2.otherBusy.value = true
        rig2.missions.agent.stream("M1", .text("Done. Fixed."))
        rig2.missions.agent.finish("M1", turn("Done. Fixed.\n```mission-result\n{\"summary\":\"S\",\"links\":[],\"assumptions\":[]}\n```"))
        check(spin { rig2.missions.status("M1") == .done }, "done2")
        rig2.missions.settle()
        check(rig2.leaderSpeech.spoken.isEmpty, "spoken while other voice busy: \(rig2.leaderSpeech.spoken)")
    }
}

func testCutInStopsAnswer() {
    onMain {
        let rig = DebriefRig()
        defer { rig.missions.agent.drain() }
        rig.player.holdFinish = true
        rig.debrief.open(id: "M1")
        rig.ask("Tell me")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .text("This is the first longer sentence. Second sentence."))
        check(spin { rig.debrief.state == .speaking }, "not speaking: \(rig.debrief.state)")
        rig.debrief.toggle()
        check(rig.missions.agent.cancelled == ["M1"] && rig.missions.status("M1") == .done, "cut in didn't stop talk")
        check(rig.debrief.state == .listening, "state \(rig.debrief.state)")
    }
}

func testTalkOffDuringChange() {
    onMain {
        let rig = DebriefRig()
        defer { rig.missions.agent.drain() }
        rig.debrief.open(id: "M1")
        rig.ask("Change it")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        check(spin { rig.debrief.state == .working }, "working")
        let startsBefore = rig.recorder.started
        check(!rig.debrief.canTalk, "canTalk true during change")
        rig.debrief.toggle()
        rig.debrief.close()
        check(rig.recorder.started == startsBefore, "recorder started during change")
        check(rig.missions.agent.cancelled.isEmpty, "change cancelled")
    }
}

func testYieldStopsAnswerButNotChange() {
    onMain {
        let rig = DebriefRig()
        defer { rig.missions.agent.drain() }
        rig.debrief.open(id: "M1")
        rig.ask("Why?")
        check(spin { rig.missions.agent.calls.count == 1 }, "call 1")
        rig.debrief.yield()
        check(rig.missions.agent.cancelled == ["M1"] && rig.debrief.state == .standby, "yield didn't stop answer")

        rig.ask("Change it")
        check(spin { rig.missions.agent.calls.count == 2 }, "call 2")
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        check(spin { rig.debrief.state == .working }, "working")
        let stoppedBefore = rig.player.stopped
        rig.debrief.yield()
        check(rig.missions.agent.cancelled == ["M1"], "yield cancelled change")
        check(rig.player.stopped > stoppedBefore, "player not stopped on yield")
    }
}

func testHotkeyHoldTalksToLeader() {
    onMain {
        let rig = DebriefRig()
        defer { rig.missions.agent.drain() }
        rig.debrief.open(id: "M1")
        rig.debrief.hotkeyPressed()
        rig.clock.value = rig.clock.value.addingTimeInterval(HoldToTalk.minimumHold + 0.1)
        rig.debrief.hotkeyReleased()
        check(spin { rig.missions.agent.calls.count == 1 }, "hotkey didn't start talk")
    }
}

func testClosingCardClosesDisplay() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        check(rig.debrief.openID == "M1", "open")
        rig.missions.control.close(id: "M1")
        check(rig.debrief.openID == nil, "still open after card closed")
    }
}

func testOpenOnlyFinishedOrTalking() {
    onMain {
        let rig = DebriefRig()
        defer { rig.missions.agent.drain() }
        rig.missions.launch("Live M2")
        rig.debrief.open(id: "M2")
        check(rig.debrief.openID == nil, "opened live card \(String(describing: rig.debrief.openID))")
    }
}

func testNoSessionCantTalk() {
    onMain {
        var noSession = sampleMission("M2", .done)
        noSession.sessionID = nil
        let rig = DebriefRig(preload: [noSession])
        rig.debrief.open(id: "M2")
        check(rig.debrief.openID == "M2" && !rig.debrief.canTalk && rig.debrief.note == "NOTHING TO DEBRIEF YET",
              "openID \(String(describing: rig.debrief.openID)) canTalk \(rig.debrief.canTalk) note \(String(describing: rig.debrief.note))")
    }
}

func testTalkToAnotherCardWhileOneChanges() {
    onMain {
        var m1 = sampleMission("M1", .done); m1.leader = TeamLeader(name: "Ana Ruiz", voice: "v1")
        var m2 = sampleMission("M2", .done); m2.leader = TeamLeader(name: "Ben Hale", voice: "v2")
        let rig = DebriefRig(preload: [m1, m2])
        rig.debrief.open(id: "M1")
        rig.ask("Change M1")
        check(spin { rig.missions.agent.calls.count == 1 }, "M1 call")
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        check(spin { rig.debrief.state == .working }, "M1 working")

        rig.debrief.open(id: "M2")
        rig.ask("Question for M2")
        check(spin { rig.missions.agent.calls.count == 2 }, "M2 call")
        rig.missions.agent.stream("M2", .text("M2 answer."))
        rig.missions.agent.finish("M2", turn("M2 answer."))
        check(spin { rig.debrief.state == .standby && rig.leaderSpeech.spoken.contains("M2 answer.") },
              "M2 spoken \(rig.leaderSpeech.spoken)")

        rig.missions.agent.stream("M1", .text("M1 report."))
        rig.missions.agent.finish("M1", turn("M1 report.\n```mission-result\n{\"summary\":\"M1 updated\",\"links\":[],\"assumptions\":[]}\n```"))
        check(spin { rig.missions.status("M1") == .done }, "M1 done")
        rig.missions.settle()
        check(!rig.leaderSpeech.spoken.contains { $0.contains("M1 report") }, "M1 report spoken while on M2: \(rig.leaderSpeech.spoken)")
        check(rig.missions.mission("M1")?.seen == false, "M1 marked seen while on M2")
    }
}

func testAnswerAfterToolIsSpokenWhenDisplayOpen() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        rig.ask("Check findings.md")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .text("Let me check."))
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Read", input: nil)]))
        rig.missions.agent.stream("M1", .text("Done, added the issue numbers."))
        rig.missions.agent.finish("M1", turn("Let me check.\n\nDone, added the issue numbers."))
        check(spin { rig.debrief.state == .standby && rig.leaderSpeech.spoken.contains { $0.contains("Done, added the issue numbers.") } },
              "spoken \(rig.leaderSpeech.spoken)")
    }
}

func testReportSpokenWhenPreambleStillPlayingAtEnd() {
    onMain {
        let rig = DebriefRig()
        rig.player.holdFinish = true
        rig.debrief.open(id: "M1")
        rig.ask("Add issue numbers")
        check(spin { rig.missions.agent.calls.count == 1 }, "call")
        rig.missions.agent.stream("M1", .text("I am updating the findings file now. Hold on."))
        check(spin { rig.debrief.state == .speaking }, "not speaking preamble")
        rig.missions.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        rig.missions.agent.stream("M1", .text("Done. Added issue numbers."))
        let full = "I am updating the findings file now. Hold on.\n\nDone. Added issue numbers.\n```mission-result\n{\"summary\":\"Updated\",\"links\":[],\"assumptions\":[]}\n```"
        rig.missions.agent.finish("M1", turn(full))
        rig.missions.settle()
        rig.player.holdFinish = false
        rig.player.playOut()
        check(spin { rig.debrief.state == .standby && rig.leaderSpeech.spoken.contains { $0.contains("Done. Added issue numbers.") } },
              "spoken \(rig.leaderSpeech.spoken)")
    }
}

func testCloseKeepsDisplayedIDUntilHidden() {
    onMain {
        let rig = DebriefRig()
        rig.debrief.open(id: "M1")
        rig.debrief.close()
        check(rig.debrief.openID == nil && rig.debrief.displayedID == "M1", "kept during close")
        rig.debrief.didHide()
        check(rig.debrief.displayedID == nil, "cleared when hidden")

        rig.debrief.open(id: "M1")
        rig.debrief.close()
        rig.debrief.open(id: "M1")
        rig.debrief.didHide()
        check(rig.debrief.openID == "M1" && rig.debrief.displayedID == "M1", "kept on reopen")
    }
}
