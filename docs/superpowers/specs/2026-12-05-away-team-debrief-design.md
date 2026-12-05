# Away team debrief: design

Status: for Josh's approval, 2026-12-05. Builds on away missions (`2026-12-05-away-missions-design.md`, PR #10).
Branch: `claude/away-team-debrief`, on top of `claude/away-missions`, as its own pull request.

## Why

A finished away mission's card lists what Josh should check before using the result (its assumptions) as small
lines under the card. They're hard to read on the side panel. And when one of them is wrong, the only way to fix it
is to tell Dax, who passes it on. Josh wants to read the flags properly, tick them off, and talk to the team that did
the work directly, the way you'd debrief an away team, without going through Dax.

## What Josh gets

- Every finished card has a **DEBRIEF** pill in place of **N TO CHECK**. It's red (the theme's `alert`) while any
  flag on that card is unticked, and the usual pill color once they're all ticked, or when there are none.
- Clicking DEBRIEF opens the **debrief display**, an LCARS panel that grows out of the side panel's left edge.
- Each away team has a **leader**: a random full name and a natural voice, picked when the mission starts and kept
  for the life of the card (restarts included).
- In the display, Josh talks to the leader. The leader answers out loud, in a sentence or three, in their own voice.
  Asking for a change sends the team back to work: the card runs, then reports back with a new result and new flags.

```
┌─ AWAY TEAM M1 · PRIYA OKAFOR ───────────────────────────┐┌ side panel
│  ╭─────╮  DRAFT SANDBOXAQ FEATURE REQUEST               ││ DONE Draft SandboxAQ…
│  │ ≋≋≋ │  TO CHECK                                      ││ [PRE-FILLED] [DRAFT]
│  ╰─────╯  ▢ Used only the saved draft: title option 1   ││ [DEBRIEF] ◂ red while
│  STANDBY  ▢ Labels :product and customer-sanchez…       ││             any ▢ is left
│  [TALK]   ▢ Gong line and @username bullets left TODO   ││
│ LOG                                                     ││
│ YOU    Is the label right?                              ││
│ PRIYA  Pylon lists SandboxAQ as customer-sanchez.       ││
└─────────────────────────────────────────────────────────┘└
```

## Goals

- Flags readable at a glance: one per row, at LOG's text size, each with a box Josh ticks once he's checked it.
- Talk to a team's leader after the team reports back, and get a short spoken answer from the session that did the
  work, so the leader remembers why it made each call.
- Change requests are ordinary mission runs: same permissions, card states, result block and links as today.
- The same Trek feel as Dax's panel: LCARS frame, a small visualizer that moves with the leader's voice.

## Non-goals

- Talking to a team while it's working. TALK is off while the card is queued, running or waiting on an approval.
- Leaders speaking unprompted. Like Dax, a leader talks only when Josh talks to it. The one exception is the report
  on a change he asked for, while he still has that card's display open.
- Dax relaying, or hearing, debrief conversations. She sees the updated card through `list_missions` as she does now.
- Designing voices at runtime, per-leader visualizer styles, or leaders talking to each other.

## Anti-goals (it fails even if it works)

- A leader voice that sounds robotic or obviously synthetic.
- The display taking the keyboard, or covering the side panel.
- A plain question changing the card's result. Only a reply that ends with a new `mission-result` block replaces it.

## Decisions

### Approach: resume the team's own session (Josh's pick)

Considered:

1. **Resume the team's session (picked).** Josh's words go to the mission's own Claude Code session
   (`claude -p --resume <sessionID>`, on `dax.missionModel`), with talk rules appended. The reply is spoken by the
   leader's voice. The leader remembers its reasoning; changes are normal runs. Each answer starts in a few seconds,
   as Dax's do, and costs a Sonnet turn.
2. **Quick answers from the report.** A smaller model answers from the result and the mission's files; changes go
   through `message_mission`. Faster and cheaper, but the leader only knows what was written down, and there are two
   engines to keep in step.
3. **Dax relays** (dropped). Puts her back in the middle of a conversation Josh wants to have on the side.

### Flags

- The flags are the result's `assumptions`, in order. Ticking toggles a box; ticks are saved on the mission
  (`missions.json`) and cleared when a new result arrives, since its flags are new.
- The card's old inline assumption list goes away; DEBRIEF opens the display instead. Clicking a card still marks it
  seen.

### Leaders

- A leader is a name and one of the bundled voices, stored on the mission. Missions saved before this change get one
  when they load.
- Names come from a built-in list of natural first and last names, kept per voice so the name fits the voice. A new
  mission avoids names and voices that open cards already use, while it can.
- `list_missions` and Dax's briefing include the leader's name, so Dax can say "Priya's team finished."

### Voices

- 6–8 voices, women and men, made once with Qwen3-TTS VoiceDesign the way Dax's was (`~/repos/dax`: styles file,
  `audition.sh`, `check-takes.sh`, `preview-clones.sh`). **Josh listens to the cloned previews and picks the set**;
  "sounds natural" is his call.
- Each is a reference clip and its transcript, shipped in the app: `Resources/Voices/<id>/default.wav`,
  `default.txt`, and a small file with the names that fit it. mlx-audio needs absolute paths; the bundle path is one.
- Speech uses the Base model Dax already uses (`dax.ttsModel`), cloning the leader's clip instead of hers, so it's as
  fast as she is and loads nothing new. mlx-audio has no seed, so the clips themselves are the voices.

### Talking

- **TALK** in the display records, transcribes with the same STT as Dax, and sends the words to the leader. While the
  display is open, Dax's hotkey talks to that leader instead of Dax; closing the display gives it back.
- Only one voice at a time: starting a debrief turn ends any Dax turn in progress (as barge-in does), and vice versa.
- A talk turn is a run of that mission. While the leader answers, the card shows running with the activity
  "TALKING WITH JOSH". Talk turns don't wait in the five-run queue.
- **A change request** can take minutes. The leader says in a sentence what it'll do, then works: its voice stops at
  its first tool call, and the card shows the usual activity lines until the run ends. From then on the run belongs to
  the card, not the display: closing the display, switching cards, or Dax starting a turn silences the leader but
  never stops the run. TALK on that card stays off until the team reports back. (Builder's call.)
- **Cutting in.** TALK or the hotkey while the leader is still answering, before any tool call, stops its voice and
  that run (the card goes back to how it was) and starts listening, as a cut-in does with Dax. (Builder's call.)
- **Ending a talk turn.** A reply without a result block puts the card back to the status, error and result it had
  before, so a FAULT card keeps its error and RESUME. It doesn't blink and Dax isn't told. A reply with a new result
  finishes the card as any run does (DONE, ticks reset), but if that card's display is open when it finishes, it's
  marked seen and Dax isn't told: Josh was there. (Builder's call.)
- **Two cards.** Josh can talk to one leader while another team works on a change he asked for. Only one voice
  speaks at a time. (Builder's call.)
- **The report after a change** (Josh's call). When a change finishes, the leader says so in a sentence or two
  ("Done. The label's fixed and the link is rebuilt."), but only if that card's display is still open and no other
  voice is speaking. Otherwise it stays quiet, and the card blinks with DEBRIEF red as for any new result.
- Talk rules, appended for these turns only: you're <name>, the team's leader, talking with Josh out loud; answer in
  one to three spoken sentences, first person, from what your team did; you may ask him one short question; no
  markdown or URLs read aloud; if he asks for a change, make it and end with a new `mission-result` block; if he's
  only asking, don't add one. The mission rules (never send, post or file) still apply.
- The reply streams into the display's LOG and is spoken sentence by sentence as it arrives, as Dax's is
  (`SentenceStream`, `CommsVoice`). LOG renders links the way the side panel's does (`LogText`).
- A reply without a result block leaves the result, links and flags as they were. One with a block replaces them,
  and the ticks reset.
- Approvals in a talk turn behave as in any mission run: the card shows WAIT with APPROVE and DENY, and the display
  shows the same question.
- The debrief LOG is saved on the mission, the last 20 lines, so reopening the display shows the conversation.

### The display

- Its own window, like the side panel's (`FlyoutPanel`), never taking the keyboard, flush against the side panel's
  left edge on the same screen and scale, top-aligned with it. About one and a half times the side panel's width; as
  tall as its content, up to the side panel's height. It opens and closes with the same LCARS grow animation.
- Layout: a header bar with the mission id and leader's name; on the left, a small visualizer (Dax's chosen
  `dax.visualizer` kind), the leader's state (STANDBY, LISTENING, WORKING, SPEAKING) and TALK; to its right, the
  mission title and the flags; LOG under both, full width.
- One display at a time. DEBRIEF on another card switches it; HIDE, Esc, or the side panel closing puts it away.
- Opens for any finished card: DONE, FAULT, CANCELLED and INT, so a leader can explain what went wrong. On FAULT,
  CANCELLED and INT cards, DEBRIEF sits beside RESUME.

## Constraints

- macOS 14, Swift 5 mode, one `swiftc` call (`install.sh`); no `@State`, `@Observable`, `@Bindable`, `@Entry`,
  `@FocusState` or `#Preview` (CI greps for them).
- Tests in `tests/run.sh`; new Foundation-only code goes in its source list. TDD as for away missions.
- Ready Room never writes Dax's `.claude/settings.json`, and passes no permission mode.
- Renders of each display state in `tools/comms`, as for the cards.

## Left to the builder

- Exact sizes, spacing and colors inside the display, within the LCARS look of the side panel.
- How the leader's visualizer gets its signal (a driver per surface reading the shared spectrum monitor is fine).
- The name lists, and the voice style descriptions for the audition, before Josh picks.
- Where the talk turn's state lives (a small model beside `MissionControl` is fine), and how TALK and the hotkey
  share the recorder and player with COMMS.
