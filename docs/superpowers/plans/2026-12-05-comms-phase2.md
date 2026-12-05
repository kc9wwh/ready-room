# COMMS Phase 2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dax starts talking on her first sentence instead of after the whole reply, you can cut her off by holding the key, the panel says what she's doing while she works, and the speech models are already loaded when you first talk to her after a reboot.

**Spec:** [kc9wwh/ready-room#4](https://github.com/kc9wwh/ready-room/issues/4), phase 2: sentence streaming, barge-in, tool status lines, warm-up. Phase 1 is in [2026-12-04-comms-phase1.md](2026-12-04-comms-phase1.md). Away missions are phase 3.

**Architecture:** Same split as phase 1. The rules live in Foundation-only files that `tests/run.sh` builds (`SentenceStream`, `ToolStatus`, `SpeechWarmup`, `CommsVoice`), and `CommsModel` drives them through its protocols, so fakes test the turn. `CommsAgent.send` gains a `progress` callback that carries her reply's text deltas and each tool call as `claude -p` streams them. AppKit stays in `CommsController` (poll timer, wake notification) and the views.

**Tech stack:** Swift 5 mode, SwiftUI + AppKit, one `swiftc` call, no third-party code. No SwiftUI macros.

## Decisions

- **What she says out loud is everything she streams,** including a line before a tool call ("Let me check Slack."). That line is spoken as soon as the tool call arrives, so you hear her before the tool runs. The log shows the same text as it streams in: her text blocks joined with a blank line, not only the last block, which is all `result.text` holds.
- **Chunks follow phase 1's rules:** one sentence per chunk, a sentence under 24 characters joined to the next, nothing over 250. A sentence counts as finished once the next one has started (or the block ends), so "Dr." and "3.5" don't end one early. A block ends at the `assistant` message Claude Code sends for it, which comes a second or so before the `result`, so her last sentence goes to synthesis then rather than waiting.
- **Synthesis runs one chunk at a time, in order, while earlier chunks play.** Qwen3-TTS 4-bit runs about 2x realtime, so one request in flight keeps ahead of playback without two requests fighting over the GPU.
- **States while she streams:** `working` until her first chunk is queued to play, then `speaking`; back to `working` if the audio runs out while a tool runs; a question for you still interrupts as `awaitingApproval`.
- **Barge-in:** pressing the hotkey, or clicking TALK, while she's transcribing, working or speaking ends the turn the way END does (stops her voice, cancels `claude`) and starts listening at once. Her voice stops on the press, so the mic doesn't hear her. A short tap while she's busy therefore just stops her, which is a useful gesture in itself. Spotify stays paused through the cut-in.
- **No barge-in while a question waits.** In `awaitingApproval` a press is still ignored, as in phase 1: cutting in would deny the tool silently, and a spoken "yes" would start a new turn rather than approve. APPROVE, DENY, END and Esc still work.
- **Muting mid-reply stops her voice at once** and drops what's queued; the text keeps streaming into the log.
- **Status lines** come from each `assistant` tool_use block: a verb and what it's on, like `READING SLACK`, `SEARCHING MAIL`, `CHECKING CALENDAR`, `READING CLAUDE.MD`, `SEARCHING THE WEB`, each ending in "…" and at most 40 characters, cut at a word. They replace WORKING in the flyout strip, the side panel's VOICE strip and the COMMS row, with the elapsed time kept. Her next text clears the line.
- **Warm-up** checks `GET /v1/models`, which lists the models mlx-audio has loaded, and loads only the missing ones with `POST /v1/models?model_name=<id>` for `dax.sttModel` and `dax.ttsModel`. It runs at launch, after wake, and on a poll (every 20 s while mlx-audio is down, every 2 min while it's up), so it notices mlx-audio coming back or restarting, and it clears MLX-AUDIO OFFLINE when it does. A model that fails to load isn't retried until mlx-audio goes down and comes back, or the Mac wakes. `dax.preload: false` turns the loading off; the offline note still works.

## Global constraints

- Builds with `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift`.
- No SwiftUI macros anywhere in `Sources`, comments included.
- Never `--dangerously-skip-permissions`.
- Renders use scratch files and never call `model.start()`.
- A parallel PR renames `newConversation()` to `newMission()` and adds mission ids to `CommsExchange`; leave those parts alone and rebase onto it.

### Task 1: Pure pieces, tests first

**Files:** `tests/SentenceStreamTests.swift`, `tests/ToolStatusTests.swift`, `tests/SpeechWarmupTests.swift`; `Sources/SentenceStream.swift`, `Sources/ToolStatus.swift`, `Sources/SpeechWarmup.swift`; `tests/run.sh` lists them.

- [x] `SentenceStream`: deltas in, speakable chunks out. Holds the last sentence until the next starts; `flush()` gives the rest and starts a new segment. Same text as `SpeechText.chunks(SpeechText.plain(...))` gives for the whole reply, however the deltas are cut (character by character included). Markdown stripped; an unclosed code fence holds back what follows it.
- [x] `ToolStatus`: built-in tools (`Read` with a file name, `Bash` from its description, `WebSearch`, `WebFetch` with the host, `Skill`, `Agent`/`Task`, `Grep`/`Glob`), MCP tools by verb and service (claude.ai connector names by id or `claude_ai_` prefix, `plugin_` servers), mail and calendar recognised from the action when the server is only an id, long details cut short.
- [x] `SpeechWarmup`: the request (`POST {mlxAudioURL}/models?model_name=…`), parsing `GET /models`, and the watch: what to load, whether to show or clear MLX-AUDIO OFFLINE, and when to look again, through launch, offline, back, restarted (models gone), a failed load, wake, and `preload: false`.
- [x] `ClaudeStream`: `.toolUse` carries each tool's input as well as its name. `ClaudeProcess` passes text deltas and tool calls to a `progress` callback, and its `streamedText` puts a blank line between text blocks. A finished text block is reported too (`.textDone`), so the model can speak the block's last sentence before the result.
- [x] `DaxConfig`: `preload`, default true.

### Task 2: The turn (`CommsModel`, `CommsVoice`)

- [x] `CommsVoice`: chunks synthesized in order, one at a time, each queued to play when ready; reports when audio starts and runs out; `drain()` waits for all of it; `stop()` and `hush()` drop the queue; a synthesis error stops it and is kept for the end of the turn.
- [x] `CommsModel`: speaks chunks as they stream; `speaking` ↔ `working` as the audio starts and runs out; a question while she speaks still shows; the log line grows as she streams; the rest is spoken after the result; a turn with no deltas speaks the result as before.
- [x] Barge-in by hotkey and by TALK in transcribing, working and speaking; ignored while awaiting approval; a tap stops her; Spotify focus stays on through the cut-in; the old turn's late events change nothing.
- [x] `activity`: set from tool calls, cleared by her next text and at the end of the turn.
- [x] Tests with fakes for each, and the phase 1 tests updated where a busy press used to be ignored.

### Task 3: Views, controller, renders

- [x] Status lines in `CommsStrip` (flyout and side panel) and the COMMS row. TALK enabled while she's busy, except while a question waits.
- [x] `CommsController`: warm-up at launch, on wake (`NSWorkspace.didWakeNotification`) and on the poll; offline note set and cleared from it.
- [x] `tools/comms`: render working with a status line, and speaking mid-stream; Read each PNG.
- [x] README and `Resources/config.example.json`: `preload`, barge-in, status lines.

### Task 4: Live check and PR

- [x] Live: warm-up against mlx-audio on 8890; a streamed `claude -p` turn through `ClaudeRunner` in `~/repos/dax` with a tool call, checking the progress events.
- [ ] `bash tests/run.sh`, the CI compile and macro grep, `./install.sh </dev/null`.
- [ ] Rebase onto main once the MISSIONS PR lands, then open the PR. Josh checks by voice: first words arrive early, cut-in, status lines, first turn after a reboot.
