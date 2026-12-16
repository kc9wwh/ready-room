import Foundation

let daxPanelModelTests: [(String, () throws -> Void)] = [
    ("testPresentOpensAndNotifies", testPresentOpensAndNotifies),
    ("testMultipleDispatchesCoalesce", testMultipleDispatchesCoalesce),
    ("testToggleCheckFlipsAndIgnoresUnknown", testToggleCheckFlipsAndIgnoresUnknown),
    ("testSyncApprovalsAutoOpensAndClears", testSyncApprovalsAutoOpensAndClears),
    ("testApprovalPanelClosesWhenLastApprovalClears", testApprovalPanelClosesWhenLastApprovalClears),
    ("testPanelContentPerMessage", testPanelContentPerMessage),
    ("testCloseKeepsPayloadForReopen", testCloseKeepsPayloadForReopen),
    ("testCodeCopyFeedback", testCodeCopyFeedback),
    ("testMissionQuestionInSharedQueue", testMissionQuestionInSharedQueue),
    ("testPresentDefersWhileQuickPaneOpen", testPresentDefersWhileQuickPaneOpen),
    ("testDispatchCoalescesWhileDeferred", testDispatchCoalescesWhileDeferred),
    ("testSyncApprovalsDefersWhileQuickPaneOpen", testSyncApprovalsDefersWhileQuickPaneOpen),
]

func samplePanelPayload(_ id: String = "p1", kind: DaxPanelKind = .brief, title: String = "Status") -> DaxPanelPayload {
    DaxPanelPayload.sanitized(id: id, kind: kind, title: title, createdAt: Date(timeIntervalSince1970: 1_000))
}

func testPresentOpensAndNotifies() {
    onMain {
        let model = DaxPanelModel()
        var opened = 0
        model.onOpened = { opened += 1 }
        check(!model.isOpen && !model.hasContent, "starts closed and empty")
        model.present(samplePanelPayload())
        check(model.isOpen && model.payload?.id == "p1", "present opens")
        check(opened == 1, "present notifies once")
    }
}

func testMultipleDispatchesCoalesce() {
    onMain {
        let model = DaxPanelModel()
        let t0 = Date(timeIntervalSince1970: 1_000)
        model.recordMissionDispatch(id: "M1", title: "Netflix prep", description: "For the call",
                                    leader: "Priya", checklist: ["Sources", "Dates"], now: t0)
        check(model.isOpen && model.payload?.kind == .dispatch, "first dispatch opens")
        check(model.payload?.missionIDs == ["M1"], "first mission id")
        check(model.payload?.fields.first?.value == "Priya", "leader shown")

        model.recordMissionDispatch(id: "M2", title: "Shopify prep", description: "Second",
                                    leader: nil, checklist: ["Sources", "Owners"], now: t0.addingTimeInterval(10))
        check(model.payload?.missionIDs == ["M1", "M2"], "coalesced ids: \(model.payload?.missionIDs ?? [])")
        check(model.payload?.checklist.map(\.text) == ["Sources", "Dates", "Owners"],
              "checklist merged without duplicates: \(model.payload?.checklist.map(\.text) ?? [])")

        model.recordMissionDispatch(id: "M3", title: "Later", description: "", leader: nil,
                                    checklist: [], now: t0.addingTimeInterval(31))
        check(model.payload?.missionIDs == ["M3"], "after 30 s it replaces: \(model.payload?.missionIDs ?? [])")
    }
}

func testToggleCheckFlipsAndIgnoresUnknown() {
    onMain {
        let model = DaxPanelModel()
        model.present(DaxPanelPayload.sanitized(kind: .brief, title: "Checks", checklist: [
            DaxPanelCheckItem(id: "a", text: "One", checked: false, detail: nil),
            DaxPanelCheckItem(id: "b", text: "Two", checked: true, detail: nil),
        ]))
        model.toggleCheck(id: "a")
        model.toggleCheck(id: "b")
        check(model.payload?.checklist.map(\.checked) == [true, false], "toggled")
        model.toggleCheck(id: "zzz")
        check(model.payload?.checklist.map(\.checked) == [true, false], "unknown ignored")
    }
}

func testSyncApprovalsAutoOpensAndClears() {
    onMain {
        let model = DaxPanelModel()
        var opened = 0
        model.onOpened = { opened += 1 }
        let mission = sampleMission("M1", .waiting)
        let daxAsk = ask("r1")
        let missionAsk = ask("r2", "Bash", "gh pr create")

        model.syncApprovals(dax: daxAsk, missions: [mission], questions: ["M1": [missionAsk]])
        check(model.isOpen && opened == 1, "new approvals open")
        check(model.pendingApprovals.map(\.request.requestID) == ["r1", "r2"], "Dax first, then missions")
        check(model.pendingApprovals[1].source == .mission(id: "M1", leader: nil), "mission source")
        check(model.hasPendingApprovals, "has pending")

        model.close()
        model.syncApprovals(dax: daxAsk, missions: [mission], questions: ["M1": [missionAsk]])
        check(!model.isOpen && opened == 1, "the same approvals don't reopen a closed panel")

        model.syncApprovals(dax: nil, missions: [mission], questions: [:])
        check(model.pendingApprovals.isEmpty && opened == 1, "cleared without reopening")
        check(!model.hasPendingApprovals, "no pending")
    }
}

func testApprovalPanelClosesWhenLastApprovalClears() {
    onMain {
        let model = DaxPanelModel()
        let mission = sampleMission("M1", .waiting)
        model.syncApprovals(dax: ask("r1"), missions: [mission], questions: [:])
        check(model.isOpen, "an approval opens it")
        model.syncApprovals(dax: nil, missions: [mission], questions: [:])
        check(!model.isOpen, "the last approval clearing closes an empty panel")

        model.present(samplePanelPayload())
        model.syncApprovals(dax: ask("r2"), missions: [mission], questions: [:])
        check(model.payload == nil, "a new approval takes the panel over")
        model.syncApprovals(dax: nil, missions: [mission], questions: [:])
        check(!model.isOpen, "the last approval clearing closes it")
    }
}

func testPanelContentPerMessage() {
    onMain {
        let model = DaxPanelModel()
        var opened = 0
        model.onOpened = { opened += 1 }
        var inFlight = 7
        model.messageID = { inFlight }
        let first = samplePanelPayload("p1", kind: .dispatch, title: "M1")
        let second = samplePanelPayload("p2", kind: .brief, title: "Brief")
        model.present(first)
        inFlight = 8
        model.present(second)
        check(model.byMessage[7]?.id == "p1" && model.byMessage[8]?.id == "p2", "each message keeps its own content")
        model.close()
        // The old pill while the new turn is still in flight: it must not steal the new message's content.
        model.open(messageID: 7)
        check(model.isOpen && model.payload?.id == "p1", "opening a message brings back its content")
        check(model.byMessage[8]?.id == "p2", "reopening an old message leaves the new one alone")
        model.open(messageID: 8)
        check(model.payload?.id == "p2", "and the new one still opens")
        check(opened == 4, "notified per open: \(opened)")
        model.clear()
        check(model.byMessage.isEmpty && model.payload == nil, "clear forgets messages")
    }
}

func testCodeCopyFeedback() {
    onMain {
        let model = DaxPanelModel()
        model.present(DaxPanelPayload.sanitized(kind: .brief, title: "Draft",
                                                code: DaxPanelCodeBlock(label: "DRAFT", text: "copy me")))
        check(model.copiedCodeText == nil, "nothing copied yet")
        model.noteCodeCopied("copy me")
        check(model.copiedCodeText == "copy me", "copy noted")
        model.clearCodeCopied(matching: "other")
        check(model.copiedCodeText == "copy me", "clearing a different text keeps the note")
        model.clearCodeCopied(matching: "copy me")
        check(model.copiedCodeText == nil, "matching clear drops the note")

        model.noteCodeCopied("copy me")
        model.present(samplePanelPayload("p2", kind: .brief, title: "Next"))
        check(model.copiedCodeText == nil, "new content drops the copy note")
    }
}

func testMissionQuestionInSharedQueue() {
    onMain {
        let model = DaxPanelModel()
        let mission = sampleMission("M1", .waiting)
        let daxAsk = ask("r1")
        let missionAsk = ask("r2", "Bash", "gh pr create")
        model.syncApprovals(dax: daxAsk, missions: [mission], questions: ["M1": [missionAsk]])
        check(model.pendingApprovals.map(\.request.requestID) == ["r1", "r2"], "queue \(model.pendingApprovals)")
        check(model.pendingApprovals.last?.source == .mission(id: "M1", leader: nil), "mission source")
        check(model.pendingApprovals.last?.id == "M1:r2", "mission id")
    }
}

func testPresentDefersWhileQuickPaneOpen() {
    onMain {
        let model = DaxPanelModel()
        var opened = 0
        model.onOpened = { opened += 1 }
        var paneOpen = true
        model.canAutoOpen = { !paneOpen }
        var inFlight = 7
        model.messageID = { inFlight }

        model.present(samplePanelPayload())
        check(!model.isOpen && opened == 0, "a QUICK pane keeps the panel closed")
        check(model.payload?.id == "p1" && model.byMessage[7]?.id == "p1", "content still recorded for its pill")

        model.open(messageID: 7)
        check(model.isOpen && opened == 1, "the pill still opens it")
        model.close()

        paneOpen = false
        inFlight = 8
        model.present(samplePanelPayload("p2"))
        check(model.isOpen && opened == 2, "with the pane gone it opens")
    }
}

func testDispatchCoalescesWhileDeferred() {
    onMain {
        let model = DaxPanelModel()
        model.canAutoOpen = { false }
        var inFlight = 7
        model.messageID = { inFlight }
        let t0 = Date(timeIntervalSince1970: 1_000)

        model.recordMissionDispatch(id: "M1", title: "One", description: "", leader: nil, checklist: [], now: t0)
        model.recordMissionDispatch(id: "M2", title: "Two", description: "", leader: nil,
                                    checklist: [], now: t0.addingTimeInterval(10))
        check(!model.isOpen, "stays closed")
        check(model.payload?.missionIDs == ["M1", "M2"], "one turn merges: \(model.payload?.missionIDs ?? [])")
        check(model.byMessage[7]?.missionIDs == ["M1", "M2"], "the pill gets the merged card")

        inFlight = 8
        model.recordMissionDispatch(id: "M3", title: "Three", description: "", leader: nil,
                                    checklist: [], now: t0.addingTimeInterval(20))
        check(model.payload?.missionIDs == ["M3"], "a new turn replaces: \(model.payload?.missionIDs ?? [])")
        check(model.byMessage[8]?.missionIDs == ["M3"] && model.byMessage[7]?.missionIDs == ["M1", "M2"],
              "each pill keeps its card")
    }
}

func testSyncApprovalsDefersWhileQuickPaneOpen() {
    onMain {
        let model = DaxPanelModel()
        var opened = 0
        model.onOpened = { opened += 1 }
        model.canAutoOpen = { false }
        let mission = sampleMission("M1", .waiting)

        model.syncApprovals(dax: ask("r1"), missions: [mission], questions: ["M1": [ask("r2")]])
        check(!model.isOpen && opened == 0, "a QUICK pane keeps the approval panel closed")
        check(model.pendingApprovals.map(\.request.requestID) == ["r1", "r2"], "the queue still fills")
        check(model.hasPendingApprovals, "the header can still say approvals wait")

        model.reopen()
        check(model.isOpen && opened == 1, "EXPAND still opens it")
    }
}

func testCloseKeepsPayloadForReopen() {
    onMain {
        let model = DaxPanelModel()
        model.present(samplePanelPayload())
        model.pinned = true
        model.close()
        check(!model.isOpen && !model.pinned && model.payload != nil, "close keeps payload, drops pin")
        model.reopen()
        check(model.isOpen, "reopen")
        model.clear()
        check(model.payload == nil && !model.isOpen && !model.hasContent, "clear")
    }
}
