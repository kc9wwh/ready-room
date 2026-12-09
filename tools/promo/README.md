# Promo images

Renders the real panel views with invented demo data (no calendar, network or Keychain access) to `docs/images/`. Demo tasks go to a scratch file in the temp folder, never `~/.config/ready-room/tasks.json`, and the spectrum is a still frame, so nothing listens to Spotify.

```bash
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom \
  $(find Sources -name '*.swift' ! -name main.swift) tools/promo/main.swift -o build/promo
build/promo Resources/Fonts docs/images
```

Writes `panel.png` (720×2480) and `header.png` (2560×1280, 2:1 for a repo header or social preview), with the top task's detail panel open. Edit the demo events in `demoModel()` and the tasks in `demoTasksFile()`.

It draws through an offscreen window rather than `ImageRenderer`, which can't draw the detail panel's text fields.

Add `variants` after the output folder to also write `panel-outline.png` (the outline theme) and `panel-paused.png` (Spotify paused), for checking the column's elbows and the paused spectrum, and `backlog.png` and `backlog-outline.png` (2444×2480): the TASKS backlog flyout open from the column, with the top task's detail beside it.
