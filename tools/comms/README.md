# COMMS renders

Renders the COMMS row and its flyout in every state (standby, the first-run mic prompt, listening, transcribing, working, working with a tool status line (before and after she says what she's doing), speaking, a tool awaiting approval (alone and with more queued), needs approval, a fault, a long history, and speaking over a pale wallpaper) with stub services, so nothing listens, speaks or runs `claude`. Tasks and the session go to a scratch folder in the temp directory, never `~/.config/ready-room/`.

```bash
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom \
  $(find Sources -name '*.swift' ! -name main.swift) tools/comms/main.swift -o build/comms
mkdir -p build/comms-renders && build/comms Resources/Fonts build/comms-renders
```

Writes `comms-<state>.png` (1580×800): the top of the panel with the flyout out to the right.

Also writes the side panel (3456×2234) in each state as `comms-panel-<state>.png`, including away mission cards: every card state, five at once with DEBRIEF red and cleared (`missions`), six started so the newest five show, one waiting for approval and one queued (`missions-live`), and the debrief display open beside the side panel (`debrief-standby`, `debrief-speaking`, `debrief-working`, `debrief-fault`). `comms-mission-light.png` is the COMMS row with a card waiting.

Also writes the MISSION LOGS pop-out (2400×1600) as `comms-mission-logs.png` (the searchable list, opening leftward from the side panel) and `comms-mission-logs-reader.png` (one debrief open in the larger in-place reader). Its sample briefs go to the scratch folder only.

Also writes the Dax ops sub-panel beside the side panel (3456×2234): a dispatch receipt with a live team and a finished prep mission (`ops-dispatch`), a queued approval with the full command (`ops-approval`), and a structured status brief with telemetry fields, checkboxes, tagged items and links (`ops-brief`), and a draft message in a verbatim code block with a COPY pill (`ops-draft`). `ops-wide` shows long tagged rows widening the panel within 2×, `ops-overflow` shows a row past the 2× cap, and `ops-overflow-hover` / `ops-overflow-hover-outline` show the Mini-Elbow hover readout over that row in Titan and Outline themes.

Also writes `viz-ring.png` (3480×776): the sensor ring at 260 pt and 58 pt in each mode (speaking, listening, working, standby, approval, fault). Frames are stepped through `VizEngine` by hand, so no timer runs.

Also writes `comms-terminal.png` (1732×1120): the Quick Access TUI flyout with a right-rail LCARS frame, right-facing connector, and representative terminal screen content including colored text and a cursor. `comms-terminal-flyout.png` (1788×1176) renders the real open `TerminalFlyoutRoot` and left-growing reveal with shadow room around the crop. No shell is started and no user files are read. `comms-slack-dock.png` renders the Slack pane's shared R2 frame and left-growing reveal; no Slack page or network is loaded. `comms-txt-dock.png` renders the Messages (TXT) pane's frame and mock conversation interior the same way.

The full-desktop quick-stack scenes show the side panel, the TUI and one dock pane together: `comms-stacked-quick` and `comms-slack-only-quick` for Slack, `comms-txt-stacked-quick` and `comms-txt-only-quick` for the Messages pane — verifying the curved stacked redline, the continuous QUICK bridge over glass, and the six built-in QUICK pills. `comms-panel-quick-apps.png` adds three configured apps at a 400 pt panel width, showing the five-column adaptive pill grid (5 + 4 rows) with mixed running/stopped colors. `comms-panel-quick-unread-titan.png` and `comms-panel-quick-unread-outline.png` show the SLACK and TXT pills lit amber for unread messages.
