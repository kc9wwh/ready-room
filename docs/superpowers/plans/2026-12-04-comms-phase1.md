# COMMS Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Hold a hotkey (or click COMMS) and talk to Dax: the mic records, mlx-audio transcribes, `claude -p` answers in `dax.workdir` in one ongoing conversation, and mlx-audio speaks the whole reply in Dax's voice while an LCARS panel shows the state.

**Spec:** [kc9wwh/ready-room#4](https://github.com/kc9wwh/ready-room/issues/4), phase 1 only: the hold-to-talk loop with whole-reply TTS, the COMMS flyout, the `dax` config block, and the README. Sentence streaming, barge-in, tool status lines and warm-up are phase 2; away missions are phase 3.

**Architecture:** Foundation-only pieces hold every rule that can be tested (`DaxConfig`, `ClaudeStream`, `VoiceProfile`, `HoldToTalk`, `DaxSession`, `SpeechText`, `WAV`, `MLXAudio`, `ClaudeRunner`) and join `tests/run.sh`. `CommsModel` runs a turn through small protocols, so it takes fakes. AppKit, AVFoundation and Carbon stay in thin adapters (`MicRecorder`, `VoicePlayer`, `Hotkey`) and the windows. The TASKS flyout's window setup, level handling and bar-then-grow sequence move into a shared `FlyoutWindow` that TASKS and COMMS both use, and it keeps one flyout open at a time.

**Tech stack:** Swift 5 mode, SwiftUI + AppKit, AVFoundation, Carbon hot keys, macOS 14, one `swiftc` call. No third-party code.

## Decisions (the issue's open questions)

- **Hotkey:** `ctrl+option+d`, as the issue suggests. Not `ctrl+option+space`, which switches input sources.
- **Conversation length:** a fresh session each day (`newSessionDaily: true`), plus **New Conversation** in the menu. Long conversations get slow and costly to resume, and a day is a natural unit for "what were we doing".
- **Focus:** COMMS never takes the keyboard when opened, by hotkey or by the COMMS button (both are "talk", not "type"). It takes focus only when you click into the panel itself, the same float-while-focused rule as TASKS.
- **Closing:** the close cap or Esc ends the turn: it stops the mic, kills `claude` and stops her voice. Opening TASKS over COMMS only hides the panel; the turn carries on.
- **A press while she's busy** (transcribing, working or speaking) is ignored in phase 1. Esc or the close cap stops her. Cutting in by holding the key is phase 2's barge-in.

## Global constraints

- Builds with `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift`.
- No SwiftUI macros anywhere in `Sources`, comments included (CI greps). `ObservableObject` + `@Published`.
- Never pass `--dangerously-skip-permissions`. Denied tools show in the panel.
- Offline renders use scratch files and never call `model.start()`.
- Mic on only while listening. The WAV exists only in memory.

### Task 1: Pure pieces, tests first

**Files:** `tests/ClaudeStreamTests.swift`, `tests/VoiceProfileTests.swift`, `tests/HoldToTalkTests.swift`, `tests/DaxSessionTests.swift`, `tests/SpeechTextTests.swift`, `tests/CommsSupportTests.swift`; then `Sources/ClaudeStream.swift`, `VoiceProfile.swift`, `HoldToTalk.swift`, `DaxSession.swift`, `SpeechText.swift`, `WAV.swift`, `MLXAudio.swift`, `ClaudeRunner.swift`, `DaxConfig.swift`; `tests/run.sh` lists them.

- [ ] `ClaudeStream`: decode each line of `tests/fixtures/claude-*.jsonl` (recorded from real `claude -p` runs, trimmed of the recorder's tool list, hook output and paths). `init` gives the session id; `stream_event` text deltas join into the reply; `assistant` `tool_use` blocks give the tool name; `result` gives text, `is_error`, `num_turns` and `permission_denials`; unknown types and subtypes decode as `.other`. A line splitter handles chunks that cut lines in half. Denials read as `WRITE · /tmp/probe.txt`, and a connector tool `mcp__<uuid>__slack_send_message` as `SLACK SEND MESSAGE`.
- [ ] `VoiceProfile`: the `transcript:` value from `voice.md` front matter, quoted or not; falls back to `default.txt`; `ref_audio` is the absolute `default.wav` path.
- [ ] `HoldToTalk`: press begins, release after 300 ms finishes, release sooner cancels, repeat presses while held do nothing, a release without a press does nothing. `HotkeySpec("ctrl+option+d")` gives Carbon key code 2 and control+option; a spec with no modifier, or an unknown key, is nil.
- [ ] `DaxSession`: no file means no session; save then load round-trips; a session from yesterday is dropped when `daily`, kept when not; a different `workdir` drops it; clear deletes it; a corrupt file reads as none.
- [ ] `SpeechText`: strips `**`, backticks, headings and list markers; links read as their text and bare URLs as "a link"; splits into chunks of at most 250 characters at sentence ends, without breaking on "e.g." or "3.5".
- [ ] `WAV`: 16-bit mono encode, and decode of mlx-audio's 24 kHz reply to float samples.
- [ ] `ClaudeRunner`: path order `dax.claudePath`, `~/.local/bin/claude`, then a login shell; arguments include `--resume` only with a session, carry the spoken-style `--append-system-prompt`, and never `--dangerously-skip-permissions`.
- [ ] `MLXAudio`: multipart transcription request with `response_format=json`; speech JSON with `ref_audio`, `ref_text` and `response_format=wav`.

### Task 2: The turn (`CommsModel`)

- [ ] Protocols `CommsSpeech`, `CommsAgent`, `CommsRecorder`, `CommsPlayer`; `CommsModel` drives `standby → listening → transcribing → working → speaking → standby`, or `needsApproval` / `error`.
- [ ] Tests with fakes: empty transcript shows DIDN'T CATCH THAT and never calls Claude; a first turn saves the session id; a stale `--resume` clears the session and retries once fresh; denials end in `needsApproval`; mlx-audio unreachable reads MLX-AUDIO OFFLINE with the fix.

### Task 3: Adapters

- [ ] `MicRecorder` (`AVAudioEngine` → 16 kHz mono, RMS level at about 30 Hz, `maxRecordSeconds` cap, permission through `AVCaptureDevice`).
- [ ] `VoicePlayer` (`AVAudioPlayerNode`, buffers in order, main-mixer tap into a `SpectrumAnalyzer` feeding COMMS's own `SpectrumMonitor`).
- [ ] `Hotkey` (Carbon `RegisterEventHotKey`, pressed and released handlers, no Accessibility permission).
- [ ] `NSMicrophoneUsageDescription` in `Resources/Info.plist`.

### Task 4: Shared flyout, COMMS section and panel

- [ ] `Sources/Flyout.swift`: `FlyoutPanel`, `FlyoutPhase`, `FlyoutWindow` (window setup, float-while-focused levels, bar-then-grow open and reverse close, one flyout at a time). `TodoFlyoutWindow` uses it; TASKS behaves as before.
- [ ] COMMS section: a gap plus `CommsSlotFrame` in the panel (shown when `dax.enabled`), a `makeDesktopOverlayPanel` slot window with the TALK pill and status, the connector drawn under the pill.
- [ ] COMMS flyout: `TodoPanelFrame` with a state-colored rail, the last exchanges in a scroll view, a level meter / working sweep / spectrum strip, approvals and errors, a PIN pill. Auto-closes `autoCloseSeconds` after she stops unless pinned.
- [ ] Menu bar: **Talk to Dax** and **New Conversation**. `Resources/config.example.json` gains the `dax` block.

### Task 5: Docs, renders, live check

- [ ] README: COMMS section, `dax` config row, the three "What it connects to" items.
- [ ] Offline renders of every flyout state with demo data (scratch files, no `model.start()`), Read each PNG.
- [ ] Live: STT and TTS against mlx-audio on 8890, and one `claude -p` turn through `ClaudeRunner` in `~/repos/dax`.
- [ ] `./install.sh </dev/null`; Josh checks on screen: first-run mic prompt, hotkey, the flyout over his wallpaper, a spoken turn end to end.
