#!/bin/bash
# Builds the Foundation-only code (tasks, and COMMS's rules and turn logic) with the tests into a small
# executable and runs it.
# The app has no test target (install.sh is one swiftc call), so this is the test suite.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name TodoTests \
  Sources/TodoModel.swift Sources/TodoGeometry.swift Sources/TodoFile.swift Sources/TodoStore.swift Sources/TodoEditor.swift Sources/TodoFlyoutLogic.swift \
  Sources/Util.swift Sources/DaxConfig.swift Sources/DaxAllow.swift Sources/Claude.swift Sources/Antigravity.swift Sources/ClaudeStream.swift Sources/ToolStatus.swift Sources/ClaudeControl.swift Sources/ClaudeRunner.swift Sources/ClaudeProcess.swift Sources/VoiceProfile.swift \
  Sources/HoldToTalk.swift Sources/DaxSession.swift Sources/SpeechText.swift Sources/SentenceStream.swift Sources/WAV.swift Sources/WAVStream.swift Sources/StreamedDownload.swift Sources/AudioResample.swift Sources/OutputLatency.swift Sources/MLXAudio.swift Sources/SpeechWarmup.swift \
  Sources/CommsMission.swift Sources/CommsModel.swift Sources/CommsVoice.swift Sources/VizSignal.swift Sources/CommsSidePanelGeometry.swift Sources/MissionLogsGeometry.swift Sources/CommsSidePanelFloat.swift Sources/OverlayLevel.swift Sources/WebOpenPanelRules.swift Sources/DaxPanelModels.swift Sources/DaxPanelModel.swift Sources/DaxPanelSizing.swift Sources/DaxPanelHoverLogic.swift \
  Sources/Weather.swift Sources/WeatherBulletin.swift Sources/Config.swift Sources/ConfigEditor.swift Sources/GlassStyle.swift Sources/DaxBriefing.swift Sources/Media.swift Sources/MediaDuck.swift Sources/PlexClient.swift \
  Sources/LCARSSpec.swift Sources/LCARSElbow.swift \
  Sources/LCARSKitLogic.swift \
  Sources/ColumnChrome.swift \
  Sources/CommsSidePanelChrome.swift \
  Sources/SystemSpecs.swift Sources/KeychronHID.swift \
  Sources/ThemePalettes.swift \
  Sources/AwayMission.swift Sources/LeaderVoices.swift Sources/TalkText.swift Sources/DebriefModel.swift Sources/MissionStore.swift Sources/MissionRun.swift Sources/MissionPaths.swift Sources/MissionControl.swift Sources/MissionLog.swift Sources/MissionMarkdownHTML.swift Sources/MCPHTTP.swift Sources/MissionTools.swift Sources/IssueTemplate.swift Sources/PanelMemory.swift Sources/LogText.swift Sources/DenyRules.swift Sources/ToolRulePattern.swift Sources/AllowRules.swift \
  Sources/TerminalPTY.swift Sources/TerminalScreen.swift Sources/TerminalSelection.swift Sources/TerminalParser.swift Sources/TerminalEmulator.swift \
  Sources/TerminalKeys.swift Sources/TerminalGeometry.swift Sources/TerminalDemo.swift Sources/TerminalSessionState.swift \
  Sources/TerminalTabs.swift Sources/TerminalRail.swift Sources/TerminalBarText.swift \
  Sources/QuickTerminal.swift Sources/T3CodeApp.swift Sources/T3CodeStatus.swift Sources/T3CodeSQLiteReader.swift Sources/SlackDockGeometry.swift Sources/SlackCounts.swift Sources/SlackPageCache.swift Sources/SlackActivityFilter.swift Sources/SlackMembersList.swift \
  Sources/MessagesPane.swift \
  Sources/LinkTarget.swift \
  Sources/DebriefChrome.swift Sources/DebriefFrame.swift \
  tests/*.swift -o build/todo-tests
build/todo-tests
