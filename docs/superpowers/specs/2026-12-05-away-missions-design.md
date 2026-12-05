# Away missions (COMMS phase 3): design

Date: 2026-12-05. Status: draft for Josh's approval.
Builds on COMMS phase 1 (#5), the Dax side panel (#6), one MISSIONS row per conversation (#8, which this replaces) and phase 2 (#9, merged: streamed speech, barge-in, tool status lines, warm-up). Spec of record for COMMS: kc9wwh/ready-room#4.

## Why

Josh talks to Dax instead of typing. Some requests take minutes, not seconds:
- drafting a feature request or bug report from a customer call
- researching a TODO from a customer call
- building a script or workflow for a customer

Today COMMS runs one turn at a time, so a long request ties up the channel and Josh waits. He wants to hand these off and keep talking. Dax acts as the lead: she starts the work, keeps track of it, and tells him when something needs him. He expects 1 to 3 missions at a time, never more than 5.

What success looks like: Josh says "turn the Acme call into a feature request." Dax says she's sending an away team, and he moves on to something else. A few minutes later the mission's card blinks. It shows a one-click link to create the issue, which he reviews on GitHub and files himself.

## Goals

1. Dax can start, check, message and cancel missions from a spoken turn.
2. Missions run at the same time, at most 5 running, each as its own Claude Code run with Josh's skills and connectors.
3. Each mission is a card in the side panel's MISSIONS section, about three rows tall: a title, a one-line description, and a live status line or the result.
4. Missions never stop to ask a question. They make the sensible call themselves and list their assumptions on the card. For example, they find the customer's label in the tools and pull call evidence with the `gong-snippet` skill.
5. A card blinks when it needs Josh, which means a tool waiting for approval or a result that's ready.
6. A finished card shows its result links and stays until Josh closes it with ×.
7. Dax mentions newly finished missions the next time Josh talks to her.
8. Cards survive a Ready Room restart. A mission that was cut off mid-run shows as interrupted and can be resumed.

## Non-goals (this phase)

- Crew. A mission consulting Chief O'Brien (the `chief-obrien` skill, which owns Josh's GitOps repo) to test Fleet changes before they go to a customer is the next step. This design leaves room for it: a mission can have its own working folder and instructions, and the mission server can grow more tools. It isn't built now.
- Missions starting other missions.
- Missions running anywhere but this Mac.
- Control from the phone beyond what Claude Code Remote Control already gives.

## Anti-goals

Any of these makes this a failure, even if it technically works:
- Something leaves the Mac without Josh's yes: filing an issue, sending a message, posting, pushing. Missions prepare drafts and links, and Josh acts on them.
- A light that blinks for noise. It blinks only for an approval or a fresh result.
- A mission sitting idle waiting for an answer.
- Dax's own conversation getting slower or blocked while missions run.

## Constraints

- Swift, SwiftUI and AppKit with no dependencies, built by one `swiftc` call in `install.sh`. CI bans SwiftUI macros (`@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState`, `#Preview`). Tests are the Foundation-only build in `tests/run.sh`, and offline renders are in `tools/comms`.
- The LCARS overlay window rules in the project skill.
- Claude Code CLI flags this relies on, all present in the installed `claude`:
  - stream-json in and out, plus `--permission-prompt-tool stdio`, both already used for Dax
  - `--mcp-config`, `--allowedTools`, `--add-dir`, `--append-system-prompt`, `--json-schema` and `--resume`
- Dax's folder is `~/repos/dax`. Its `CLAUDE.md` says to ask before changing anything outside the folder. Its `.claude/settings.json` approves reads automatically and asks before writes.
- Phase 2 (#9) is merged. Mission status lines reuse its `ToolStatus`, and mission runs reuse its streaming `ClaudeProcess`.
- Claude Code permission order: an `ask` rule beats an `allow` rule. Dax's settings list `Edit`, `Write` and `NotebookEdit` under `ask`, so `--allowedTools` alone can't let a mission write freely. The README also promises Ready Room never writes to that settings file.

## Approaches considered

1. **Mission tools over a local MCP server (picked).**
   - How it works: Ready Room serves a small MCP server on 127.0.0.1 with a token made fresh at each launch. Dax's runs get it through `--mcp-config`, with tools to start, list, message and cancel missions.
   - For: she gets real answers back, the tool descriptions travel with the tools, and it leaves room for crew tools later.
   - Against: it's the most plumbing, a minimal HTTP and JSON-RPC server in Swift.
2. **A command-line helper.**
   - How it works: `install.sh` also builds a `ready-room mission …` command that talks to the app over a local socket. Dax runs it through Bash, with a permission rule so it doesn't ask.
   - For: less code, and it can do everything option 1 can.
   - Against: how to use it lives in her `CLAUDE.md` instead of in the tools, and every call is a shell command.
3. **Tags in her reply.**
   - How it works: Dax writes `<away-mission …>` in her answer, and Ready Room parses it and launches the mission.
   - For: the least code.
   - Against: it depends on her getting the format right every time, and she can't confirm a launch within the same turn.

Ruled out:
- **Missions as Claude desktop sessions:** Ready Room has no supported way to start or watch them, and approvals wouldn't reach the cards.
- **Background agents inside Dax's own turn:** they end when her turn's process exits.

Josh picked option 1 on 2026-12-05.

## Design

### Pieces

- **Mission server:**
  - MCP over HTTP on 127.0.0.1, on a random port, with a random bearer token made at each launch.
  - Only Dax's runs get its config. Missions don't, so no mission starts another this phase.
- **Mission control:** the model that owns the mission list, the queue, the running processes, their approvals and persistence. The views and the briefing read from it.
- **Mission runs:** one `claude -p` process per running mission. They reuse `ClaudeProcess`, the live permission prompts (`ClaudeControl`) and phase 2's `ToolStatus`.
- **Cards:** in MISSIONS.
- **Briefing:** `DaxBriefing` gains a missions block.

### Mission tools (what Dax sees)

| Tool | Takes | Does | Returns |
|---|---|---|---|
| `start_mission` | `title`, `description`, `brief` | Starts it now, or queues it if 5 are running | The id, plus "running" or "queued, n ahead" |
| `list_missions` | nothing | Reads every card | For each: id, title, status, current activity, elapsed time, result summary and links |
| `message_mission` | `id`, `message` | Finished or interrupted: resumes its Claude session with the message and sets it running. Running: holds the message and sends it when the current run ends. Delivering mid-run instead, through stream-json input, is the builder's call if Claude Code handles it cleanly | Whether it was sent or held |
| `cancel_mission` | `id` | Stops it; the card shows ENDED | Confirmation |

The `start_mission` fields:
- `title` is short enough for one card row, about 40 characters.
- `description` is one line.
- `brief` is Dax's full instructions to the away team: the customer, which call, and what to produce.

Dax's runs approve these four automatically (`--allowedTools` for the server's tools), so they never prompt.

A short "Away missions" section goes in `~/repos/dax/CLAUDE.md`. It tells Dax:
- **When to send a mission rather than answer herself:** anything that will take more than about a minute, or anything like a feature request or bug report from a call, research, or building a script or workflow.
- **Josh can override her either way:** "make that an away mission," or "do it now, I'll wait."
- **What to say:** one sentence on what she sent.
- **Status questions:** use `list_missions` when he asks about one.

### A mission run

- **Folder:** it runs in `~/repos/dax`, so it gets Dax's `CLAUDE.md`, her settings, and Josh's connectors and skills.
- **Its own output folder:** `~/repos/dax/missions/<yyyy-mm-dd>-<slug>/`, for anything it writes.
- **Model:** `dax.missionModel`, default `sonnet`, passed as `--model`. Dax's own turns keep Josh's global model.
- **What it may do without asking:** see Permissions below.
- **Mission rules,** appended to its system prompt:
  - You're an away mission, and nobody can answer questions.
  - Make the sensible call and record it as an assumption.
  - Find the customer's label in the tools, and use `gong-snippet` for call evidence.
  - Never send, post or file anything. Prepare drafts and links instead. `feature-request` and `bug-report` already produce a pre-filled create-issue link.
  - Before drafting a GitHub issue, fetch the repo's current template with `issue_template` and follow it over any template a skill carries.
  - Finish with the result.
- **Result:**
  - Structured final output through `--json-schema`:
    - `summary`, one line
    - `links`: each a label plus a URL or file path
    - `assumptions`: a list of strings
  - If structured output doesn't work with stream-json, the builder parses a final JSON block from her last message instead.
  - A mission that ends without a result shows DONE, with the last line of its reply as the summary.
- **Status line:** phase 2's `ToolStatus` turns the run's tool calls into a line, like "READING THE GONG TRANSCRIPT…".
- **How many at once:** at most 5 running, held in a constant. A sixth waits in a first-in, first-out queue, and its card shows QUEUED.

### Permissions

Josh's call: missions read freely and ask before changing anything.

- **Reads are approved up front.** Ready Room passes missions an allowlist through `--allowedTools`:
  - the read-only connector tools these missions use: Gong transcripts and search, GitHub issue and label reads, Slack reads and search, Salesforce and Pylon reads, Fleet reads, MacWhisper
  - the scripts Josh's skills run, like `gong-snippet`'s `scripts/gong_link.py` and the `python3 -c` that `feature-request` uses to build its create-issue link
  - The list lives in config as `dax.allow` (first named `missionAllow`; Dax's own turns use it too since Josh's first voice test), with a default the builder compiles from what `feature-request`, `bug-report`, `gong-snippet` and a research mission actually call. Josh can edit it.
- **Writes in its own folder are approved by Ready Room.** The permission prompt reaches Ready Room over stdio, and Ready Room answers yes itself when every path the tool touches resolves inside the mission's folder (symlinks resolved, no `..` escapes). This is a path check, not a guess from tool names.
- **Everything else goes to the card:**
  - writes outside the folder
  - any connector call not on the allowlist, including creating drafts on a service (a Gmail or Slack draft)
  - running a script the mission built
  - Bash beyond the read-only commands Dax's settings already allow
- **Never available to missions,** through `--disallowedTools`: `AskUserQuestion`, and VoiceMode's `converse` and `service`.

### Card

A sketch, newest at the bottom as MISSIONS is today:

```
[ACT ] Acme SSO feature request                       4m
       FR from Tuesday's Acme call: SCIM group sync
       ▸ READING THE GONG TRANSCRIPT…
[WAIT] Globex FileVault key rotation                  12m
       Bash script and a Fleet policy for Globex
       WRITE · ~/repos/fleet-gitops/…   [APPROVE] [DENY]
[DONE] Initech TODO: macOS 26 support                  ×
       Found two open issues and wrote up what's missing…
       FINDINGS ↗   2 TO CHECK
```

- **Row 1:** a status chip, the title, and either the elapsed time while it runs or × once it's finished. The chips:
  - ACT, running
  - QUEUED
  - WAIT, waiting on approval
  - DONE
  - FAULT
  - ENDED, cancelled
  - INT, interrupted by a restart
- **Row 2:** the description, or once it's done, the result's summary. (Changed after Josh's first voice test, when a done card's summary showed nowhere.)
- **Row 3:**
  - Running: the status line with phase 1's working sweep.
  - Waiting: the tool, with APPROVE and DENY.
  - Done: the result links, each its label's first word (URLs open in the browser, paths in Finder), and "N TO CHECK", the assumptions, which shows them when clicked. Missions list at most three, only guesses Josh should check before using the result.
  - Fault: the error, with RESUME.
  - Interrupted: RESUME.
- **Blinking:**
  - The chip blinks for WAIT, and for a fresh DONE or FAULT until Josh clicks the card, one of its links, or ×.
  - While the side panel is hidden, or Dax is set to the flyout, the COMMS row in the main panel shows a blinking light as long as any card wants attention.
- **Flyout mode** *(my call; Josh uses panel mode)*: cards live only in the side panel. In flyout mode, clicking the COMMS row's blinking light opens the side panel. That's the one exception to the one-surface-per-setting rule.
- **Fit:**
  - Up to 5 cards fit before LOG gives way, since `CommsSidePanelStack` gives MISSIONS its natural height as long as LOG keeps its minimum.
  - Past that, the oldest cards drop off the top, as `NewestRowsLayout` does today. Josh expects 5 or fewer.

### What happens to today's MISSIONS rows (#8)

Josh's call: the cards replace them.
- MISSIONS shows only away-mission cards. Its header counts them: "N RUNNING · M FINISHED".
- Dax's own conversation lives in VOICE and LOG. Her own approvals keep showing in VOICE, as they do now.
- The VOICE button stays **NEW MISSION**, and the menu item **New Mission** (Josh, after trying the build; this design had sent them back to NEW CONVO). They start a new conversation with Dax and leave mission cards alone.
- #8's per-conversation model (`CommsMission`, `missions`, `openMission`, `joinMission`) and its tests are removed or reused for the cards. That's the builder's call.

### Dax hears about missions

`DaxBriefing` adds a short "Away missions" block to each message she gets:
- running missions with their status lines
- missions that finished since her last message, with their summaries

That way she can say "The Acme FR is ready" on the next turn without a tool call. She doesn't interrupt Josh unprompted. The block goes in the message, not the system prompt, so the prompt cache keeps working, the same reason the rest of the briefing is there.

### Persistence

`~/.config/ready-room/missions.json` holds, for each card:
- id, title, description and brief
- its folder and Claude session id
- its status, and when it started and finished
- its result: summary, links and assumptions
- whether Josh has seen it

What happens to it:
- **On every change:** the file is written.
- **At launch:** missions that were running or queued become INTERRUPTED, because their processes are gone.
- **RESUME,** on the card or through `message_mission`: resumes the session, telling it Ready Room restarted and to carry on, or passing the message.
- **Closing a card:** removes it from the file. The mission's folder stays.

### Approvals with several runs

- **Each run:** it keeps its own queue of questions, and its card shows the oldest.
- **Dax's own turn:** it keeps showing its question in VOICE, as it does today.
- **A run that has ended:** a question from it gets a no, the same rule phase 1 uses.

## Left to the builder

- MCP transport details: streamable HTTP; the JSON-RPC methods `initialize`, `tools/list` and `tools/call`; a Network.framework listener; how the config file and token reach `--mcp-config` (a temp file readable only by Josh's user).
- The exact permission rules that let a mission write freely in its own folder: `--allowedTools` patterns, or `--add-dir` plus settings.
- Card metrics, colors within the theme, and blink timing.
- How elapsed time and assumptions are shown.
- Tests:
  - In `tests/run.sh`: the Foundation-only parts, meaning tool handlers and schemas, the queue, persistence and restart handling, the briefing block, and result parsing.
  - In `tools/comms`: renders of cards in each state.

## Calls made without asking Josh

Check these while reading. Each is easy to change:
- Flyout mode: cards only in the side panel; the blinking light opens it.
- A mission's time limit is separate from Dax's `turnTimeoutSeconds`: `dax.missionTimeoutMinutes`, default 30. Past it, the mission is stopped and the card shows FAULT with RESUME.
- A mission waiting on approval counts toward the five, since its process is still running.
- Mission processes are killed when Ready Room quits, and show INTERRUPTED at the next launch.
- The VoiceMode plugin's tool-use sounds are muted in mission processes. The builder finds the switch, an environment variable or a flag.
- Drafts created on a service (Gmail, Slack) ask first, the same as sending, following the rule in Dax's `CLAUDE.md`.

## Decided by Josh (2026-12-05)

- Missions run concurrently, with Dax as lead, and never stop to ask questions.
- The review step is the result link. Josh files the issue himself.
- Mission tools over a local MCP server.
- Missions read freely and ask before changing anything (Permissions).
- Cards replace the per-conversation MISSIONS rows. NEW MISSION keeps its label (decided after the first install; it had gone back to NEW CONVO with the cards).
- Missions run on Sonnet by default.
