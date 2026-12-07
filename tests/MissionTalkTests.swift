import Foundation

let missionTalkTests: [(String, () throws -> Void)] = [
    ("testTalkResumesWithTalkRules", testTalkResumesWithTalkRules),
    ("testAnswerWithoutBlockRestoresCard", testAnswerWithoutBlockRestoresCard),
    ("testFaultCardKeepsErrorAfterTalk", testFaultCardKeepsErrorAfterTalk),
    ("testChangeWithBlockFinishesCard", testChangeWithBlockFinishesCard),
    ("testWatchedChangeIsSeenAndNotReported", testWatchedChangeIsSeenAndNotReported),
    ("testStopBeforeToolRestores", testStopBeforeToolRestores),
    ("testStopAfterToolKeepsRun", testStopAfterToolKeepsRun),
    ("testTalkRefusedWhileLiveOrNoSession", testTalkRefusedWhileLiveOrNoSession),
    ("testTalkSkipsQueue", testTalkSkipsQueue),
    ("testQuitMidTalkKeepsCard", testQuitMidTalkKeepsCard),
    ("testDaxMessageDuringTalkIsHeld", testDaxMessageDuringTalkIsHeld),
    ("testDaxCancelDuringAnswerRestores", testDaxCancelDuringAnswerRestores),
    ("testBadBlockRestoresCard", testBadBlockRestoresCard),
    ("testFailedAnswerRestoresAndReports", testFailedAnswerRestoresAndReports),
    ("testStaleTalkFails", testStaleTalkFails),
    ("testChangeBlockOnlyAfterToolUsesSummary", testChangeBlockOnlyAfterToolUsesSummary),
]

private struct EndRecord: Equatable {
    let id: String
    let end: TalkEnd
    init(_ id: String, _ end: TalkEnd) { self.id = id; self.end = end }
}

@MainActor
private func talkRig(_ missions: [AwayMission] = [sampleMission("M1", .done)]) -> (rig: MissionRig, ends: Box<[EndRecord]>) {
    let rig = MissionRig(preload: MissionFile(nextNumber: missions.count + 1, missions: missions))
    let ends = Box<[EndRecord]>([])
    rig.control.onTalkEnded = { ends.value.append(EndRecord($0, $1)) }
    return (rig, ends)
}

func testTalkResumesWithTalkRules() {
    onMain {
        let (rig, _) = talkRig()
        defer { rig.agent.drain() }
        let name = rig.mission("M1")?.leader?.name ?? ""
        check(rig.control.talk(id: "M1", text: "Is the label right?") == .started, "talk outcome")
        check(spin { rig.agent.calls.count == 1 }, "call not launched")
        check(rig.agent.calls[0].id == "M1"
              && rig.agent.calls[0].prompt == MissionPrompt.talk(leader: name, text: "Is the label right?")
              && rig.agent.calls[0].resume == "s-M1"
              && rig.agent.calls[0].mode == .talk(leader: name), "call \(rig.agent.calls[0])")
        check(rig.status("M1") == .running
              && rig.control.activity["M1"] == MissionControl.talkingActivity
              && rig.control.talking["M1"] == .answering, "live talk state")
        check(rig.mission("M1")?.debrief == [DebriefLine(speaker: .josh, text: "Is the label right?")], "debrief")
    }
}

func testAnswerWithoutBlockRestoresCard() {
    onMain {
        let (rig, ends) = talkRig()
        rig.control.acknowledge(id: "M1")
        let before = rig.mission("M1")
        check(rig.control.talk(id: "M1", text: "Is the label right?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.finish("M1", turn("Yes, it's customer-sanchez."))
        check(spin { ends.value.count == 1 }, "didn't end")
        let after = rig.mission("M1")
        check(after?.status == .done
              && after?.result == before?.result
              && after?.finished == before?.finished
              && after?.seen == true
              && after?.reported == before?.reported, "card not restored")
        check(rig.control.talking["M1"] == nil && rig.control.activity["M1"] == nil, "talk state left over")
        check(ends.value == [EndRecord("M1", .answered)], "ends \(ends.value)")
        check(after?.debrief.last == DebriefLine(speaker: .leader, text: "Yes, it's customer-sanchez."), "debrief \(String(describing: after?.debrief))")
    }
}

func testFaultCardKeepsErrorAfterTalk() {
    onMain {
        var faulted = sampleMission("M1", .fault)
        faulted.error = "Stopped after 30 min"
        let (rig, ends) = talkRig([faulted])
        check(rig.control.talk(id: "M1", text: "What happened?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.finish("M1", turn("We timed out reading Slack."))
        check(spin { ends.value.count == 1 }, "ended")
        check(rig.status("M1") == .fault && rig.mission("M1")?.error == "Stopped after 30 min", "error lost")
    }
}

func testChangeWithBlockFinishesCard() {
    onMain {
        let (rig, ends) = talkRig()
        rig.control.toggleCheck(id: "M1", index: 0)
        check(rig.mission("M1")?.checked == [0], "ticked")
        check(rig.control.talk(id: "M1", text: "Fix the label") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.stream("M1", .text("I'll fix the label."))
        let edit = [ToolCall(name: "Edit", input: .object(["file_path": .string("/tmp/fr.md")]))]
        rig.agent.stream("M1", .tools(edit))
        check(rig.control.talking["M1"] == .changing && rig.control.activity["M1"] == ToolStatus.line(edit),
              "phase \(String(describing: rig.control.talking["M1"])) activity \(String(describing: rig.control.activity["M1"]))")
        rig.agent.stream("M1", .text("\n\nDone. The label's fixed."))
        let full = "I'll fix the label.\n\nDone. The label's fixed.\n\n```mission-result\n{\"summary\":\"FR redrafted\",\"links\":[],\"assumptions\":[\"Label guessed\"]}\n```"
        rig.agent.finish("M1", turn(full))
        check(spin { ends.value.count == 1 }, "ended")
        check(rig.mission("M1")?.result?.summary == "FR redrafted"
              && rig.mission("M1")?.checked == []
              && rig.mission("M1")?.seen == false
              && rig.mission("M1")?.reported == false, "changed card")
        check(ends.value == [EndRecord("M1", .changed(report: "Done. The label's fixed."))], "ends \(ends.value)")
    }
}

func testWatchedChangeIsSeenAndNotReported() {
    onMain {
        let (rig, ends) = talkRig()
        rig.control.watch("M1")
        check(rig.control.talk(id: "M1", text: "Fix the label") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        rig.agent.stream("M1", .text("Done. Fixed it."))
        let full = "Done. Fixed it.\n```mission-result\n{\"summary\":\"FR redrafted\",\"links\":[],\"assumptions\":[]}\n```"
        rig.agent.finish("M1", turn(full))
        check(spin { ends.value.count == 1 }, "ended")
        check(rig.mission("M1")?.seen == true && rig.mission("M1")?.reported == true, "watched change")
    }
}

func testStopBeforeToolRestores() {
    onMain {
        let (rig, ends) = talkRig()
        check(rig.control.talk(id: "M1", text: "Why?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        check(rig.control.stopTalk(id: "M1"), "stopTalk refused")
        check(rig.agent.cancelled == ["M1"] && rig.status("M1") == .done, "not restored")
        check(ends.value == [EndRecord("M1", .stopped)], "ends \(ends.value)")
        rig.settle()
        check(rig.status("M1") == .done && ends.value == [EndRecord("M1", .stopped)], "changed after settle")
    }
}

func testStopAfterToolKeepsRun() {
    onMain {
        let (rig, ends) = talkRig()
        defer { rig.agent.drain() }
        check(rig.control.talk(id: "M1", text: "Change it") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        check(!rig.control.stopTalk(id: "M1"), "stopped a change")
        check(rig.agent.cancelled.isEmpty && rig.status("M1") == .running && ends.value.isEmpty, "cancelled change")
    }
}

func testTalkRefusedWhileLiveOrNoSession() {
    onMain {
        var noSession = sampleMission("M3", .done)
        noSession.sessionID = nil
        let rig = MissionRig(preload: MissionFile(nextNumber: 2, missions: [noSession]))
        defer { rig.agent.drain() }
        rig.launch("Live") // becomes M2
        check(rig.control.talk(id: "M2", text: "x") == .busy, "live card")
        check(rig.control.talk(id: "M3", text: "x") == .unavailable, "no session")
        check(rig.control.talk(id: "M9", text: "x") == .unavailable, "unknown card")
    }
}

func testTalkSkipsQueue() {
    onMain {
        let rig = MissionRig(preload: MissionFile(nextNumber: 2, missions: [sampleMission("M1", .done)]))
        defer { rig.agent.drain() }
        for n in 2...6 { rig.launch("T\(n)") }
        check(rig.control.talk(id: "M1", text: "Quick question") == .started, "queued instead of started")
        check(spin { rig.agent.calls.count == 6 }, "6 calls")
    }
}

func testQuitMidTalkKeepsCard() {
    onMain {
        let (rig, _) = talkRig()
        defer { rig.agent.drain() }
        check(rig.control.talk(id: "M1", text: "Question") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        check(rig.store.load().missions.first?.status == .done, "saved running while answering")
        rig.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        check(rig.store.load().missions.first?.status == .running, "saved done while changing")
    }
}

func testDaxMessageDuringTalkIsHeld() {
    onMain {
        let (rig, ends) = talkRig()
        defer { rig.agent.drain() }
        check(rig.control.talk(id: "M1", text: "Is it right?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        check(rig.control.message(id: "M1", text: "Add the Gong link") == .held, "not held")
        rig.agent.finish("M1", turn("Yes.", session: "s-M1"))
        check(spin { rig.agent.calls.count == 2 }, "held message not sent")
        check(ends.value == [EndRecord("M1", .answered)], "ends \(ends.value)")
        check(rig.agent.calls[1].prompt == "Add the Gong link"
              && rig.agent.calls[1].resume == "s-M1"
              && rig.agent.calls[1].mode == .work, "call 2 \(rig.agent.calls[1])")
    }
}

func testDaxCancelDuringAnswerRestores() {
    onMain {
        let (rig, ends) = talkRig()
        check(rig.control.talk(id: "M1", text: "Why?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        check(rig.control.cancel(id: "M1"), "cancel refused")
        check(rig.status("M1") == .done && ends.value == [EndRecord("M1", .stopped)], "status \(String(describing: rig.status("M1"))) ends \(ends.value)")
    }
}

func testBadBlockRestoresCard() {
    onMain {
        let (rig, ends) = talkRig()
        let before = rig.mission("M1")?.result
        check(rig.control.talk(id: "M1", text: "Fix it") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.finish("M1", turn("Fixed.\n```mission-result\n{\"summary\": \n```"))
        check(spin { ends.value.count == 1 }, "ended")
        check(rig.status("M1") == .done && rig.mission("M1")?.result == before, "bad block changed result")
        check(ends.value == [EndRecord("M1", .answered)], "ends \(ends.value)")
        check(rig.mission("M1")?.debrief.last == DebriefLine(speaker: .leader, text: "Fixed."),
              "debrief \(String(describing: rig.mission("M1")?.debrief))")
    }
}

func testFailedAnswerRestoresAndReports() {
    onMain {
        let (rig, ends) = talkRig()
        check(rig.control.talk(id: "M1", text: "Why?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.finish("M1", turn("x", isError: true, errors: ["API Error"]))
        check(spin { ends.value.count == 1 }, "ended")
        check(rig.status("M1") == .done && ends.value == [EndRecord("M1", .failed("API Error"))], "ends \(ends.value)")
    }
}

func testStaleTalkFails() {
    onMain {
        let (rig, ends) = talkRig()
        check(rig.control.talk(id: "M1", text: "Why?") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        let gone = ClaudeTurn(sessionID: nil, result: nil, streamedText: "", stderr: "No conversation found with session ID: s-M1")
        rig.agent.finish("M1", gone)
        check(spin { ends.value.count == 1 }, "ended")
        check(rig.status("M1") == .done && rig.agent.calls.count == 1, "retried or didn't restore")
        check(ends.value == [EndRecord("M1", .failed("This team's conversation is gone from this Mac."))], "ends \(ends.value)")
    }
}

func testChangeBlockOnlyAfterToolUsesSummary() {
    onMain {
        let (rig, ends) = talkRig()
        check(rig.control.talk(id: "M1", text: "Add issue numbers") == .started, "started")
        check(spin { rig.agent.calls.count == 1 }, "launched")
        rig.agent.stream("M1", .tools([ToolCall(name: "Edit", input: nil)]))
        let full = "```mission-result\n{\"summary\":\"Added issue numbers to findings.md\",\"links\":[],\"assumptions\":[]}\n```"
        rig.agent.stream("M1", .text(full))
        rig.agent.finish("M1", turn(full))
        check(spin { ends.value.count == 1 }, "ended")
        check(ends.value == [EndRecord("M1", .changed(report: "Added issue numbers to findings.md"))], "ends \(ends.value)")
    }
}
