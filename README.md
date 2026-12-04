# Ready Room

![Ready Room: an LCARS-inspired briefing panel for your Mac, showing the time, weather, Claude and Antigravity usage, a week of calendar events, five pinned tasks with one task's details open beside them, and Spotify with its spectrum analyzer](docs/images/header.png)

The captain's morning briefing for your Mac. An LCARS-inspired panel on your desktop shows the time, your next engagement, a compact weather strip, Claude and Antigravity usage, a week of calendar events, and your top five tasks. It sits behind every window on a transparent background, so it floats on your wallpaper.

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

The panel ignores clicks so it never gets in your way. The exceptions are the TASKS section and the AUDIO section's previous / play-pause / next buttons, which take clicks and sit just above your desktop icons. Everything else interactive is in its menu bar item:

- **New Task…** and **Backlog** open the task panel (see [Tasks](#tasks))
- **Join** the meeting in progress, or the next one with a Zoom, Meet, Teams or Webex link
- **Play/Pause**, **Next Track** and **Previous Track** for Spotify, while the Spotify app is open
- **Calendars**: every calendar in Calendar.app, grouped by account, with a check to show or hide each
- **Theme**: `titan`, `enterprise`, `grayscale`, `outline`, `picard`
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

## Configure

Settings live in `~/.config/ready-room/config.json` and apply within 15 seconds of saving. Every key is optional.

| Key | What it does |
|---|---|
| `theme` | Color theme (see above). `colors` overrides single roles, e.g. `{ "accent": "#FFCC66" }`; role names are in `Sources/Theme.swift`. |
| `wxBase` | A [weewx-lcars](https://github.com/kc9wwh/weewx-lcars) station URL for live readings. Leave empty to use Open-Meteo only. |
| `lat`, `lon` | Location for the forecast and US weather alerts. Read from the station when `wxBase` is set. |
| `units` | `temp`: `fahrenheit` or `celsius`; `wind`: `mph`, `kmh`, `ms`, `kn`; `precip`: `inch` or `mm`. |
| `layout` | `top`, `left`, `bottom` margins, `width`, `railWidth`, `scale`, `screen` (index of the display), `backdropOpacity` (0–1) and `backdropBlur` for a dark glass backing. |
| `hour24` | 24-hour clock and event times. |
| `atmos` | `enabled`, and `hours` in the hourly strip. |
| `registry` | The label on the top bar. |
| `agenda` | `days` ahead, `includeAllDay`, `hideDeclined`, `excludeCalendars` (by name), and `excludeTitles`: hide events whose title contains a phrase (case-insensitive), or matches a regex written as `"/pattern/"`. |
| `claude` | `enabled`: show 5-hour and weekly Claude plan usage. `refreshMinutes` (default 10, minimum 5): how often to ask. |
| `antigravity` | `enabled`: show Antigravity's session and weekly quotas. The section appears once Antigravity has been seen running. |
| `spotify` | `enabled`: show what the Spotify app is playing at the bottom of the panel, with previous, play/pause and next buttons there and in the menu bar. The section appears while Spotify is open with a track loaded. `analyzer` (default true): a spectrum analyzer under the track, drawn from Spotify's audio (macOS 14.2 or later). |
| `tasks` | `enabled`: show the TASKS section. |
| `pace` | Colors usage meters by burn rate. A tick on each meter marks where an even pace would be: under it is normal, within `warnWithin` points below or up to `alertOver` points past it is yellow, further past is red. `enabled: false` falls back to fixed 70% / 90% thresholds. |

## What it connects to

- **Calendar.app** through EventKit, on your Mac only.
- **`~/.config/ready-room/tasks.json`** for your tasks. They're never sent anywhere.
- **Your weewx-lcars station**, if `wxBase` is set.
- **api.open-meteo.com** for the forecast, and **api.weather.gov** for US alerts.
- **api.anthropic.com**, only when `claude.enabled` is true. It reads the token Claude Code keeps in your login Keychain, through macOS's `security` tool the way Claude Code itself does (so there's no Keychain prompt), and asks the same usage endpoint Claude Code's `/usage` uses. That endpoint isn't a documented public API and may change. It needs Claude Code logged in with a Claude subscription, not an API key. Its rate limit is shared with every Claude Code session on your account, so with several sessions open it can answer 429 for a while; Ready Room backs off and keeps showing the last good numbers.

- **Antigravity's own language server on 127.0.0.1**, if Antigravity is running. Ready Room reads its port and local token from `~/.gemini/antigravity/daemon/` (or, on older builds, finds it with `ps` and `lsof`) and asks it for quota, the same way Antigravity's UI does. It's an internal interface and may change with Antigravity updates.

- **The Spotify app on your Mac**, if it's open and `spotify.enabled` is true. Track changes come from the notification Spotify broadcasts to other apps. Reading the current track at launch and sending play/pause/next/previous use Apple Events, so macOS asks once whether Ready Room may control Spotify; choose **OK**. To change that later: System Settings › Privacy & Security › Automation. Spotify's servers and web API aren't involved.

- **Spotify's audio output**, for the spectrum analyzer, if `spotify.analyzer` is true and you're on macOS 14.2 or later. Ready Room hears Spotify alone, through a Core Audio process tap, never the microphone or other apps, and only while Spotify is playing. Nothing is recorded or saved: the sound is turned into bar heights in memory. macOS asks once whether Ready Room may record system audio, and shows its recording indicator in the menu bar while Spotify plays. To change that later: System Settings › Privacy & Security › Screen & System Audio Recording.

Nothing else, and nothing is sent anywhere except those requests.

## Notes

- **Signing.** On first install, `install.sh` offers to create a self-signed code-signing certificate, "Ready Room Local Signing", in your login keychain. It never leaves your Mac and needs no Apple account. Signing with it gives the app a stable identity, so macOS keeps its calendar and Spotify approvals when you reinstall. macOS asks for your password once to trust it, and may ask once whether `codesign` can use its key (choose Always Allow). Decline, and the app is signed ad hoc, which means re-approving after each reinstall. `./uninstall.sh --purge` removes the certificate.
- LCARS is a design language from Star Trek. This is an unofficial fan project, not affiliated with or endorsed by Paramount or CBS.

## License

MIT for the code; see `LICENSE`. The bundled Antonio font is under the SIL Open Font License 1.1; see `Resources/Fonts/OFL.txt`.
