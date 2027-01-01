import Foundation

// A tiny test harness: each test calls `check`, failures are collected, and the process exits 1 if any failed.

var failures: [String] = []
var currentTest = ""

func check(_ ok: Bool, _ msg: @autoclosure () -> String, file: String = #fileID, line: Int = #line) {
    if !ok { failures.append("\(currentTest) — \(file):\(line): \(msg())") }
}

func run(_ name: String, _ body: () throws -> Void) {
    currentTest = name
    do { try body() } catch { failures.append("\(name) — threw \(error)") }
}

let mediaAndPlexTests: [(String, () throws -> Void)] = glassStyleTests + logTextTests + denyRulesTests + mediaTests + mediaDuckTests + plexClientTests
let daxPanelTests: [(String, () throws -> Void)] = daxPanelModelsTests + daxPanelModelTests + daxPanelSizingTests + daxPanelHoverTests
let miscFeatureTests: [(String, () throws -> Void)] = allowRulesTests + systemSpecsTests + antigravityTests

let allTests: [(String, () throws -> Void)] = modelTests + geometryTests + fileTests + editorTests + commsSidePanelTests + terminalPTYTests + terminalScreenTests + terminalParserTests + terminalKeysTests + terminalSelectionTests + terminalGeometryTests + terminalDemoTests + terminalSessionStateTests + terminalEmulatorTests + terminalViewContractTests
    + claudeUsageTests + claudeStreamTests + claudeControlTests + claudeProcessTests + audioResampleTests + outputLatencyTests + voiceProfileTests + holdToTalkTests + daxSessionTests + daxBriefingTests + calendarDedupeTests + agendaJoinTests + speechTextTests + commsSupportTests
    + commsModelTests + daxDisplayTests + vizSignalTests + overlayLevelTests
    + awayMissionTests + leaderVoicesTests + talkTextTests + missionRunTests + missionPathsTests + missionControlTests + missionTalkTests + debriefModelTests + mcpHTTPTests + missionToolsTests + missionLogTests
    + speechWarmupTests + sentenceStreamTests + toolStatusTests + commsVoiceTests + fastReplyTests + commsStreamingTests + mediaAndPlexTests + daxPanelTests
    + missionLogsGeometryTests
    + lcarsSpecTests
    + lcarsElbowTests
    + lcarsKitTests
    + columnChromeTests
    + commsSidePanelChromeTests
    + themePalettesTests
    + weatherTests
    + terminalTabsTests
    + quickTerminalTests
    + configEditorTests
    + messagesPaneTests
    + slackDockGeometryTests
    + slackCountsTests
    + slackPageCacheTests
    + slackActivityFilterTests
    + slackMembersListTests
    + t3CodeStatusTests
    + slackDockFocusTests
    + webOpenPanelTests
    + todoFlyoutLogicTests
    + debriefChromeTests
    + linkTargetTests
    + miscFeatureTests

for (name, body) in allTests { run(name, body) }

if failures.isEmpty {
    print("all \(allTests.count) tests passed")
} else {
    failures.forEach { print("FAIL \($0)") }
    print("\(failures.count) failure(s) in \(allTests.count) tests")
    exit(1)
}
