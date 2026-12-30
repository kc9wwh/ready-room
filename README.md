# Ready Room

![Ready Room: an LCARS-inspired briefing panel for your Mac, showing the time, weather, Claude and Antigravity usage, a week of calendar events, five pinned tasks with one task's details open beside them, and Spotify with its spectrum analyzer](docs/images/header.png)

The captain's morning briefing for your Mac. An LCARS-inspired panel on your desktop shows the time, your next engagement, a compact weather strip, Claude and Antigravity usage, a week of calendar events, and your top five tasks. Optionally, COMMS gives you a push-to-talk voice assistant backed by Claude Code. It sits behind every window on a transparent background, so it floats on your wallpaper.

It's a small native app with no third-party code: SwiftUI, AppKit, EventKit and the Security framework, built from source on your Mac by `install.sh`. There's no signing, no package manager and no auto-updater; you run what's in this repo.

## Install

Requires macOS 14 (Sonoma) or later and the Xcode command-line tools (`xcode-select --install`).

```bash
git clone --branch v1.0.0 https://github.com/kc9wwh/ready-room.git
cd ready-room
./install.sh
```

The installer builds `Ready Room.app` into `~/Applications` and starts it at login with a LaunchAgent. On first run macOS asks for calendar access, and, if Spotify is open, whether Ready Room may control it.
To update: `git fetch --tags && git checkout <new tag> && ./install.sh`. To remove: `./uninstall.sh` (add `--purge` to delete your config too).

## Menu bar

The panel ignores clicks so it never gets in your way. The exceptions are active ATMOS weather alerts, the TASKS section, the COMMS row, the MEDIA section's AUDIO / VIDEO tabs, and its previous / play-pause / next buttons, which take clicks and sit just above your desktop icons. Clicking an active weather alert line (or choosing **Weather Bulletin…** in the menu bar) opens an LCARS bulletin flyout you can scroll through or have read aloud (`AVSpeechSynthesizer` with an optional 1050 Hz attention tone). Everything else interactive is in its menu bar item:

- **Talk to Dax**, **New Mission**, **Dax Appears In** (the flyout or a side panel) and **Visualizer**, when COMMS is on (see [COMMS](#comms))
- **New Task…** and **Backlog** open the task panel (see [Tasks](#tasks))
- **Join** the meeting in progress, or the next one with a Zoom, Meet, Teams or Webex link
- **Play/Pause**, **Next Track** and **Previous Track** for Spotify, while the Spotify app is open
- **Calendars**: every calendar in Calendar.app, grouped by account, with a check to show or hide each
- **Theme**: `titan`, `enterprise`, `grayscale`, `outline`, `picard`
- **Look**: LCARS R2, after the TheLCARS.com Classic and Picard templates: one-piece elbows, segmented bars, coded rail panels and pill buttons. The rules are in [docs/design/lcars-r2.md](docs/design/lcars-r2.md).
- **Glass**: **Glass Background** puts the panel and its flyouts on a pane of Liquid Glass (macOS 26 or later; earlier versions get the system blur), and a slider sets its tint from Clear to Light
- **Open Config…**, **Reload**, **Quit**

## Tasks

The TASKS section shows the five tasks you've pinned, highest priority first. Click a task and its details grow out to the right of the column: title, notes, priority and due date, saved as you type. Click the priority pill at a task's left to mark it done. **+** adds a task (pinned if there's a free slot), and **BACKLOG** lists every task, sortable by priority, due date, age or title, where you choose which five are pinned. Esc or the close cap puts the panel away.

While you're working in it, the task panel floats above your other windows. Click into another app and it settles back onto the desktop.

Tasks live in `~/.config/ready-room/tasks.json` and nowhere else. You can edit the file by hand; Ready Room picks up changes within 15 seconds. If the file can't be read, it's moved aside as `tasks.json.bad-<time>` and the section says so.

### Adding tasks from another tool

To fill the list from a script or another app, write the same file:

```json
{
  "version": 1,
  "tasks": [
    {
      "id": "6F1C2A9E-3B4D-4E5F-8A7B-1C2D3E4F5A6B",
      "title": "Ship FR for Acme",
      "notes": "Gong snippet in the thread",
      "priority": "high",
      "due": "2026-12-08",
      "pinned": true,
      "done": false,
      "created": "2026-12-04T22:20:00Z",
      "completed": null
    }
  ]
}
```

| Key | What it takes |
|---|---|
| `tasks` | Required. A file without this array is treated as unreadable and moved aside, never overwritten. |
| `title` | Required. Blank titles are dropped; longer than 200 characters is cut. |
| `id` | A UUID string. Keep it stable: a task with no id gets a new one each time the file is read, until Ready Room saves it. When two tasks share an id, the first wins. |
| `notes` | Free text, up to 10,000 characters. |
| `priority` | `none`, `low`, `medium` or `high`. Anything else reads as `none`. |
| `due` | A day as `"YYYY-MM-DD"`, or `null`. An invalid date reads as `null`. |
| `pinned` | Shows the task on the panel. Only five open tasks show, highest priority, then soonest due, then oldest. A done task is never pinned. |
| `done`, `completed` | `completed` is an ISO-8601 time, kept only while `done` is true. |
| `created` | An ISO-8601 time. Missing means the time the file was read. |

When writing it:

- Write to a temporary file and rename it over `tasks.json`, so Ready Room never reads half a file.
- Read the file, change it and write it back, rather than replacing it, or you'll drop edits made on the panel.
- If you change the task that's open in the task panel at that moment, the panel's copy of that task wins.

## COMMS

COMMS is push-to-talk with a voice assistant: hold a hotkey, say something, let go, and she answers out loud. What you say goes to [Claude Code](https://docs.claude.com/en/docs/claude-code/overview) (`claude -p`) running in a folder you choose, and the reply is spoken back in a cloned voice. Speech to text and text to speech run on your Mac through [mlx-audio](https://github.com/Blaizzy/mlx-audio), as [VoiceMode](https://github.com/mbailey/voicemode) sets it up. It's off until you set `dax.enabled`.

- **Hold ⌃⌥D** (or click **TALK**), speak, and let go (or click **SEND**). A tap shorter than 0.3 seconds does nothing, so a slip doesn't start a turn.
- Hold it again (or click **TALK**) while she's working or talking to cut her off: she stops, the turn ends as **END** would end it, and she listens. A tap while she's busy just stops her. While a question waits for **APPROVE** or **DENY**, the hotkey and TALK do nothing.
- By default she appears in a flyout that grows out of the TALK button, with the conversation so far, a small voice visualizer while you talk and she speaks, and a sweep, a timer and what she's doing while she works (**READING SLACK…**, **SEARCHING MAIL…**, **CHECKING CALENDAR…**). Its rail changes color with the state.
- It never takes the keyboard from the app you're in. Click it to scroll or select text. **PIN** keeps it open; otherwise it goes away `dax.autoCloseSeconds` after she finishes. Click the status line to bring it back. Esc or the close cap stops everything: the mic, Claude and her voice.
- **Dax Appears In › Side Panel** in the menu, or **DOCK ▸** on the flyout, gives her a column of her own on the right edge of the screen instead: her state and when the conversation started, a large voice visualizer, her away missions (**MISSIONS**, see [Away missions](#away-missions)), the conversation so far (**LOG**, where a link in her reply shows as its label or its site and opens on a click), and whether mlx-audio is up (**SYS**). **◂ POP OUT** sends her back to the flyout. Switching mid-turn moves her without stopping the turn or losing a question that's waiting.
- The side panel opens when you talk to her and stays out until you put it away: **HIDE**, Esc once you've clicked into it, or the COMMS row's status line, which also brings it back. A turn in progress carries on while it's away, and it never closes by itself. If it was out when Ready Room quit, it's out again when Ready Room starts, so an update doesn't put it away. Like the flyout, it doesn't take the keyboard when it opens. It floats above your windows while she listens, works and talks, and for `dax.autoCloseSeconds` after she finishes (or after you open it while she's idle), so you can read her reply; then it goes back onto the desktop behind them until you click it or talk to her again.
- On the side panel, **END** stops the turn (the mic, Claude, her voice and any question waiting) but leaves the panel out. **MUTE** shows her replies as text without speaking them, until you click it again or Ready Room restarts. **NEW MISSION** starts a new conversation, ending any turn in progress. Away mission cards keep going.
- **Visualizer** in the menu picks how her voice is drawn: **Sensor Ring**, **Bloom**, **Ripple Field** or **Signal Trace**. It moves only while you talk and while she works or speaks. **Show in Flyout Too** puts the small one in the flyout; turn it off for a level meter and her voice's spectrum instead.
- One conversation carries on from turn to turn (`claude --resume`). By default a new one starts each day; **New Mission** in the menu or on the side panel starts one now.
- Tools that folder's `.claude/settings.json` allows just run. Anything else that Claude Code would ask about is asked on the panel instead: it shows the tool and what it wants to touch (**AWAITING APPROVAL**, rail in amber) and the turn waits, with its time limit paused, until you click **APPROVE** or **DENY**. Approving lets that one call run, in the same turn. Denying tells her no and not to try another way. On the flyout, Esc or the close cap denies and ends the turn; on the side panel, **END** does. Ready Room never passes `--dangerously-skip-permissions` or a permission mode, and never writes to that settings file.
- Asking on the panel uses the control messages Claude Code exchanges with the Claude Agent SDK over stdin and stdout (`--input-format stream-json --permission-prompt-tool stdio`). They aren't a documented CLI contract, so a future Claude Code could change them. If that happens, the tool is refused rather than run, and the panel shows what she wanted (**NEEDS APPROVAL**) so you can allow it in `.claude/settings.json` or do it in Claude Code. A tool that a deny rule in that settings file matches is refused the same way, since Claude Code never asks about it: the panel names the rule, and it can't be approved there.
- Approvals from Dax and from her away missions meet in one place: when a tool request waits, the **OPS** sub-panel pops out to the left of the side panel with the whole command or path (no one-line cut), the queue (**1 OF 2**), and **APPROVE** / **DENY**. Answering there or on the side panel clears both. The same sub-panel shows what she'd otherwise read aloud: the dispatch receipt when a team leaves, and structured relays she sends with `show_panel` (telemetry fields, tickable checklists, tagged lists and link chips). It never takes the keyboard; it floats while an approval waits and for `dax.autoCloseSeconds` after, then drops back to the desktop. **PIN** keeps it out, **HIDE** dismisses it, and **OPS** on the approval strip brings it back.
- **TERMINAL** in QUICK opens a terminal pane beside the side panel, or shrinks it back. Each tab is a login zsh, listed down the pane's right rail (01, 02, ...): click one to switch, right-click it to close it, or **+** (⌘T) for another, up to six. ⌘1-9 and ⌘⇧[ / ⌘⇧] switch too, and ⌘W closes the active tab. Tabs keep running while the pane is shrunk; **CLOSE** ends them all.
- **T3 CODE** in QUICK opens or fronts the T3 Code app. Its pill is dim when T3 Code isn't running, steadily blue while it runs, and blinks peach when an approval or input is waiting. A new fault blinks red; a new completion stays steadily green until you click the pill.
- **SLACK** and **TXT** in QUICK blink amber while they have unread messages and their pane isn't open. Opening the pane keeps its pill steady; closing it with unread messages still there resumes the blink until they're read. TXT starts checking for unread messages after its pane has been opened once.
- `quick.apps` adds up to six other macOS app launchers to the QUICK grid. QUICK sizes its uniform pills and picks four to six columns from the COMMS bar width, keeping at least four pills per row and balancing the rows. Labels that don't fit truncate with an ellipsis. Each launch pill launches or fronts its app, restores a minimized window, or minimizes the focused visible window when that app is already in front. It is lit while the app runs and dark when it doesn't, with no app-specific attention colors. See [Configure](#configure).
- Each message starts with a short briefing of what the panel shows: the time, the weather and forecast, today's and tomorrow's events, and your open tasks. She answers "what's the weather?" or "what's next?" from it rather than looking it up, which can take her fifteen seconds. It goes in the message, not her system prompt, so Claude's cache over the conversation keeps working. A section that's turned off, or a calendar Ready Room can't read, is left out. `dax.briefing: false` turns it off.
- She starts talking as soon as the first sentence of her reply has streamed in, rather than after the whole reply, and her voice plays as mlx-audio makes it, about a second of audio at a time, while the next sentence follows. Claude Code takes about two seconds to start, so Ready Room starts it while you're still talking (a stray tap doesn't), and stops it if nothing is sent. Anything she says before using a tool ("Let me check Slack.") is spoken straight away, and the conversation shows her reply as it streams. **MUTE** while she's talking stops her at once. Her turn ends at Claude Code's result, without waiting for the CLI to save the conversation and exit; the next turn waits for that, if it hasn't finished.
- Active media (Spotify or Plex) lowers in volume while you talk and she answers, and comes back up after.
- Ready Room keeps her speech models loaded, so the first turn after a restart isn't slow: at launch, after your Mac wakes, and whenever mlx-audio comes back, it asks mlx-audio which models it has loaded and loads `dax.sttModel` and `dax.ttsModel` if they're missing. It looks again every two minutes, or every 20 seconds while mlx-audio is down, and **MLX-AUDIO OFFLINE** clears when it's back. `dax.preload: false` stops the loading; the offline note still works.

The first time, macOS asks whether Ready Room may use the microphone. To change that later: System Settings › Privacy & Security › Microphone.

| `dax` key | Default | What it does |
|---|---|---|
| `enabled` | `false` | Shows the COMMS row and registers the hotkey. |
| `name` | `"DAX"` | Her name on the panel. |
| `workdir` | `~/repos/dax` | The folder `claude` runs in. Its `CLAUDE.md` is her persona; its `.claude/settings.json` says which tools she may use. |
| `claudePath` | `""` | Where `claude` is. Empty tries `~/.local/bin/claude`, then your login shell's `PATH`. |
| `model` | `""` | The model her own turns run on. Empty uses Claude Code's default. |
| `effort` | unset | How hard her turns think: `low`, `medium`, `high`, `xhigh` or `max`. Unset uses Claude Code's default; set it only if your `claude` supports `--effort`. |
| `hotkey` | `"ctrl+option+d"` | Hold to talk. One key plus at least one of `ctrl`, `option`, `cmd` (`shift` allowed too). |
| `mlxAudioURL` | `http://127.0.0.1:8890/v1` | The mlx-audio server. |
| `sttModel`, `ttsModel` | Parakeet v3, Qwen3-TTS 1.7B | The speech-to-text and text-to-speech models it loads. |
| `voice` | `~/.voicemode/voices/dax` | A VoiceMode voice profile: `default.wav` plus `voice.md` with the clip's transcript. |
| `maxRecordSeconds` | `60` | Longest you can talk in one turn. |
| `turnTimeoutSeconds` | `300` | How long Claude gets before the turn is stopped. |
| `autoCloseSeconds` | `8` | How long the flyout stays after she finishes; `0` keeps it until you close it. The side panel stays out either way, and floats in front of your windows this long after she finishes; `0`, not at all. |
| `newSessionDaily` | `true` | Start a new conversation each day. `false` keeps one going until **New Mission**. |
| `duckMedia` | `true` | Lower active media (Spotify or Plex) volume while you talk to her (also reads the older `pauseSpotify` key). |
| `duckVolume` | `0.2` | Fraction of current volume while ducked (`0` to `1`). |
| `display` | `"flyout"` | Where Dax appears: `flyout` grows out of the COMMS row; `panel` is a side panel on the right edge. |
| `visualizer` | `"ring"` | `ring`, `bloom`, `mesh` or `scope`. |
| `visualizerInFlyout` | `true` | The flyout uses the visualizer instead of bars. |
| `briefing` | `true` | Start each message with what the panel shows, so she can answer from it. |
| `preload` | `true` | Load the speech models in mlx-audio at launch, after wake and when it comes back. |
| `missionModel` | `"sonnet"` | The model away missions run on, including a debrief talk turn. |
| `missionEffort` | unset | The same for away missions, debrief talk turns included. |
| `missionTimeoutMinutes` | `30` | How long one mission run gets before it's stopped, from 5 to 240. |
| `allow` | read-only tools | The tools Dax and her missions use without asking, added to Dax's own settings: reads and searches in Gong, Meetings, Zoom, GitHub, Slack, Gmail, Calendar, Drive, Docs, Sheets, Slides, Claude Docs and Data, Salesforce, Pylon, Fleet and MacWhisper, skills, and the gong-snippet skill's link script if it's installed. A list here replaces all of it. |
| `allowExtra` | `[]` | Rules saved by **ALWAYS ALLOW** on an approval: the exact command, file path, domain or tool you allowed. Ready Room answers a question a saved rule covers itself, in the run that's going and every later one. A list here adds to `allow`; it doesn't replace it. Patterns work too: `Bash(git *)`, or `Edit(//Users/you/repos/dax/**)` to let Dax and her missions create and change files anywhere in her folder (`Edit` covers Write, and `//` makes the path absolute). Ready Room's own matching understands exact paths and Bash patterns; a path pattern is left to Claude Code. |

### Away missions

Anything that would take Dax more than about a minute, like a feature request or bug report from a call, research, or a script for a customer, she sends as an away mission instead of doing it while you wait. It's a `claude -p` run of its own, in the background and in the same folder, and it shows as a card in MISSIONS. She tells you in a sentence what she sent, and you can keep talking to her. "Do it now, I'll wait" has her do it herself. Telling her a mission got something wrong sends it back to that mission (message_mission), which runs again with the message on the same card — never a second mission for a job that already has one.

- A card has three rows: a chip with where it stands (**QUEUED**, **ACT**, **WAIT**, **DONE**, **FAULT**, **ENDED** or **INT**), its title and how long it's been going; a line on what it's for, or once it's done, what it found or made; and what it's doing now, or once it's done, its links and **DEBRIEF** (beside **RESUME** on **FAULT**, **ENDED** and **INT**). A web link opens in your browser; a file shows in Finder. **DEBRIEF** is red while any flag on the card is unticked, and turns the usual pill color once they're all checked off.
- Clicking **DEBRIEF** opens the debrief display flush against the side panel's left edge: the team's leader name, a small voice visualizer, **TALK** and **HIDE**, the flags as tick boxes (saved on the mission), and the debrief log.
- When Dax sends a team, the ops sub-panel pops out as the receipt: the mission and its leader, what it's doing, the 3–6 scope items it's checking (sent with the launch), and **CANCEL**. She says one short sentence instead, like "Team's away on M13 - details on your display", rather than reading the brief aloud. Two teams sent in one turn share the one receipt. **DEBRIEF** on a finished row in the sub-panel hands off to the debrief display.
- Each away team gets a leader with a natural full name and a bundled voice (`Resources/Voices/<id>/`, falling back to Dax's voice if none are bundled). Click **TALK** in the display—or hold Dax's hotkey while the display is open—to talk directly to that leader, who answers out loud in 1–3 sentences from the mission's own Claude Code session (`claude -p --resume`). Only one voice speaks at a time: talking to a leader stops Dax, and vice versa.
- A plain question leaves the card's status, result and ticks as they were. Asking for a change starts a normal mission run (**TALKING WITH JOSH**, then tool activity lines) and replaces the result and resets the ticks when a new `mission-result` arrives; if the display is still open and no other voice is speaking, the leader reports what changed out loud. Closing the display, switching cards, or talking to Dax stops an answer in progress, while any requested change keeps running on its card.
- Up to five run at once. The rest wait for a free bay (**QUEUED**). Talk turns skip the five-run queue.
- Missions don't stop to ask you questions. They read with the tools in `dax.allow`, and write in the missions folder, `<workdir>/missions/` — scratch files in their team folder `<date>-<title>`, and what they make for you in their md brief `<stardate>-m<N>-<title>.md` at its root — without asking. Anything else, like writing outside that folder, posting or sending, waits on its card for **APPROVE** or **DENY**. They never use VoiceMode.
- A mission doesn't file issues. It builds a pre-filled GitHub create-issue link for you to review and submit yourself, and saves a body too long for a link in its folder as `issue-body-<title>.md`.
- Before drafting an issue, a mission fetches the repo's current template from its `.github/ISSUE_TEMPLATE` folder (its `issue_template` tool), and follows that over any copy a skill carries. Ready Room fetches it from GitHub without a token and hands it back word for word. If GitHub can't be reached, the mission uses the template it has and lists that as an assumption.
- A chip blinks while its card waits for you, or once it has finished or failed until you click the card. While the side panel is away, or Dax is in the flyout, an amber light blinks on the COMMS row too; click it to bring out the side panel.
- **CLEAR** closes a finished card; its folder stays. **RESUME** runs a failed, cancelled or interrupted one again, carrying on where it was. Cards are kept in `~/.config/ready-room/missions.json`, so they survive a restart, and one that was running then shows **INT**.
- Dax hears what her missions are doing at the start of each message and mentions the ones that just finished. Ask her how one is going, have her cancel it, or have her tell it something.
- Ready Room hands Dax and her missions their mission tools from a small MCP server of its own. It runs while COMMS is on, listens on 127.0.0.1 only, and needs a token made at launch (or for each run), passed to `claude` in a private config file.

## Configure

Settings live in `~/.config/ready-room/config.json` and apply within 15 seconds of saving. Every key is optional.

| Key | What it does |
|---|---|
| `theme` | Color theme (see above). `colors` overrides single roles, e.g. `{ "accent": "#FFCC66" }`; role names are in `Sources/ThemePalettes.swift`. |
| `glass` | `true` puts the panel on Liquid Glass cut to the LCARS frame's outline, in any theme. `glassTint` (0–0.2, default 0.05) darkens it, from clear to light. Both are set from the menu bar's **Glass** menu. |
| `wxBase` | A [weewx-lcars](https://github.com/kc9wwh/weewx-lcars) station URL for live readings. Leave empty to use Open-Meteo only. |
| `lat`, `lon` | Location for the forecast and US weather alerts. Read from the station when `wxBase` is set. |
| `units` | `temp`: `fahrenheit` or `celsius`; `wind`: `mph`, `kmh`, `ms`, `kn`; `precip`: `inch` or `mm`. |
| `layout` | `top`, `left`, `bottom` margins, `width`, `railWidth`, `scale`, `screen` (index of the display), `backdropOpacity` (0–1) and `backdropBlur` for a dark backing behind the panel (used when `glass` is off). |
| `hour24` | 24-hour clock and event times. |
| `atmos` | `enabled`, `hours` in the hourly strip, `alertTone` (default `true`, plays a brief 1050 Hz tone before reading a weather bulletin), and `voice` (optional macOS speech voice name or identifier for weather bulletins). |
| `registry` | The label on the top bar. |
| `agenda` | `days` ahead, `includeAllDay`, `hideDeclined`, `excludeCalendars` (by name), and `excludeTitles`: hide events whose title contains a phrase (case-insensitive), or matches a regex written as `"/pattern/"`. |
| `claude` | `enabled`: show 5-hour, weekly and extra-usage Claude plan meters. `source`: `"web"` (default, uses `claude.ai`) or `"oauth"` (uses Claude Code's Keychain token). `refreshMinutes` (default 10, minimum 5): how often to ask. Switchable from the menu bar's **Claude** submenu; `claude.ai` sessions live in `~/.config/ready-room/claude.json` (`0600` permissions). |
| `antigravity` | `enabled`: show Antigravity's session and weekly quotas. The section appears once Antigravity has been seen running. |
| `spotify` | `enabled`: show what the Spotify app is playing in the MEDIA section at the bottom of the panel, with previous, play/pause and next buttons there and in the menu bar. In AUDIO mode the section appears while Spotify is open with a track loaded. `analyzer` (default true): a spectrum analyzer under the track, drawn from Spotify's audio (macOS 14.2 or later). |
| `media` | `"audio"` (default) or `"video"`: what the MEDIA section shows, Spotify or the Plex viewscreen. The AUDIO and VIDEO tabs under MEDIA on the rail, and **Media** in the menu, switch it and write it here. |
| `plex` | `url`: where VIDEO loads Plex Web from. Default `https://app.plex.tv/desktop`; a server's own `http://<server>:32400/web` works too. Plex Web runs in WebKit inside the MEDIA section, zoomed out so its full player menu (subtitles, audio tracks) fits; sign in once and it stays signed in. Putting VIDEO away pauses it. **DECK** on the MEDIA rail (in VIDEO mode) or **Media ▸ On Deck…** opens an On Deck & search flyout using Plex PIN sign-in; its token is stored locally in `~/.config/ready-room/plex.json` (`0600` permissions). |
| `tasks` | `enabled`: show the TASKS section. |
| `quick` | `apps`: up to six extra QUICK app launchers, each with a `label` (up to 8 characters; labels that don't fit the pill truncate with an ellipsis) and `bundleID`, for example `{ "label": "NOTES", "bundleID": "com.apple.Notes" }`. To find an app's bundle ID, run `osascript -e 'id of app "Notes"'`. Blank or duplicate entries are ignored. |
| `dax` | COMMS, the push-to-talk voice assistant; see [COMMS](#comms). |
| `pace` | Colors usage meters by burn rate. A tick on each meter marks where an even pace would be: under it is normal, within `warnWithin` points below or up to `alertOver` points past it is yellow, further past is red. `enabled: false` falls back to fixed 70% / 90% thresholds. |

## What it connects to

- **Calendar.app** through EventKit, on your Mac only, except today's and tomorrow's events in COMMS's briefing (below).
- **`~/.config/ready-room/tasks.json`** for your tasks. They're never sent anywhere, except their titles in COMMS's briefing (below).
- **Your weewx-lcars station**, if `wxBase` is set.
- **api.open-meteo.com** for the forecast, and **api.weather.gov** for US alerts.
- **claude.ai** (or **api.anthropic.com**), only when `claude.enabled` is true. With `claude.source` set to `"web"` (default), it uses your `claude.ai` session key (from **Claude ▸ Sign In to claude.ai…** or **Paste Session Key…**) kept in `~/.config/ready-room/claude.json` (`0600` permissions), along with WebKit's Cloudflare clearance cookies for `claude.ai`, to ask `/api/organizations`, `/usage`, and `/overage_spend_limit`. With `claude.source` set to `"oauth"`, it reads the token Claude Code keeps in your login Keychain through macOS's `security` tool (no Keychain prompt) and asks the same usage endpoint Claude Code's `/usage` uses. Both are undocumented interfaces that may change; Ready Room backs off on 429s or Cloudflare checks and keeps showing the last good numbers.

- **Antigravity's own language server on 127.0.0.1**, if Antigravity is running. Ready Room reads its port and local token from `~/.gemini/antigravity/daemon/` (or, on older builds, finds it with `ps` and `lsof`) and asks it for quota, the same way Antigravity's UI does. It's an internal interface and may change with Antigravity updates.

- **The Spotify app on your Mac**, if it's open and `spotify.enabled` is true. Track changes come from the notification Spotify broadcasts to other apps. Reading the current track at launch and sending play/pause/next/previous use Apple Events, so macOS asks once whether Ready Room may control Spotify; choose **OK**. To change that later: System Settings › Privacy & Security › Automation. Spotify's servers and web API aren't involved.

- **Spotify's audio output**, for the spectrum analyzer, if `spotify.analyzer` is true and you're on macOS 14.2 or later. Ready Room hears Spotify alone, through a Core Audio process tap, never the microphone or other apps, and only while Spotify is playing. Nothing is recorded or saved: the sound is turned into bar heights in memory. macOS asks once whether Ready Room may record system audio, and shows its recording indicator in the menu bar while Spotify plays. To change that later: System Settings › Privacy & Security › Screen & System Audio Recording.

- **The microphone**, only when COMMS is on and only while you hold the hotkey or after you click TALK. The sound is kept in memory, never written to disk, and sent to mlx-audio on your Mac.

- **mlx-audio on 127.0.0.1:8890** (`dax.mlxAudioURL`), when COMMS is on, to turn what you said into text and her reply into speech, and every few minutes to see whether it's up and has her models loaded (loading them if not, with `dax.preload`). It runs on your Mac; VoiceMode installs and starts it.

- **The `claude` CLI in `dax.workdir`**, when COMMS is on. Ready Room runs `claude -p` there and writes what you said to its stdin, along with your APPROVE or DENY for each tool it asks about. With `dax.briefing` on, what you said follows a short block of what the panel shows: the time, the weather, today's and tomorrow's events, and your open tasks' titles, priorities and due dates (never their notes). It does whatever that folder's `CLAUDE.md` and `.claude/settings.json` allow, plus what you approve, which can include Claude's own connectors. Claude Code talks to Anthropic as it always does. The current conversation's id is kept in `~/.config/ready-room/dax-session.json`.

Nothing else, and nothing is sent anywhere except those requests.

## Titan LCARS for T3 Code

The Titan.DS palette and LCARS R2 frame are also available as a self-contained theme for T3 Code. Antonio Regular and Bold are embedded in the theme, along with the font license, so one JSON file can be shared or reinstalled without a separate font installation.

- Build, install, and sharing instructions: [tools/t3-theme/README.md](tools/t3-theme/README.md)
- Shareable theme file: [tools/t3-theme/dist/titan-lcars.json](tools/t3-theme/dist/titan-lcars.json)

## Notes

- **Signing.** On first install, `install.sh` offers to create a self-signed code-signing certificate, "Ready Room Local Signing", in your login keychain. It never leaves your Mac and needs no Apple account. Signing with it gives the app a stable identity, so macOS keeps its calendar and Spotify approvals when you reinstall. macOS asks for your password once to trust it, and may ask once whether `codesign` can use its key (choose Always Allow). Decline, and the app is signed ad hoc, which means re-approving after each reinstall. `./uninstall.sh --purge` removes the certificate.
- LCARS is a design language from Star Trek. This is an unofficial fan project, not affiliated with or endorsed by Paramount or CBS.

## License

MIT for the code; see `LICENSE`. The bundled Antonio font is under the SIL Open Font License 1.1; see `Resources/Fonts/OFL.txt`.
