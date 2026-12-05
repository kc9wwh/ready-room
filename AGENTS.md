# Working on Ready Room

These notes are for any AI agent working on Ready Room, including Claude Code and Antigravity. Read them before you change anything. The README covers what the app does; this file covers how to work on it.

## Build, test, see it

- **Tests:** `bash tests/run.sh`. There's no Xcode project and no test target: the script compiles the listed `Sources/*.swift` files together with `tests/*.swift` into one executable. When you add a source file that tests need, add it to the list in `tests/run.sh`. When you add a test, register it in its file's test array.
- **CI compile:** `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift -o build/ReadyRoom`. Run it before you push: CI's compiler is slower than a Mac's and gives up on expressions a Mac compiles. Long `+` chains of strings or arrays are the usual cause, so build those from parts instead.
- **No SwiftUI macros.** CI fails on `@State`, `@Observable`, `@Bindable`, `@Entry`, `@FocusState` and `#Preview`, because the app builds with the command-line tools alone, without full Xcode. Keep view state in an `ObservableObject` instead.
- **Install:** `./install.sh </dev/null` builds the app, installs it and relaunches it. A relaunch stops anything Ready Room is running, such as Dax's turn or her away missions.
- **Renders:** `tools/comms` draws the COMMS panels with stand-in services. See `tools/comms/README.md` for the build command. The images are full-screen; crop the side panel out with `sips` and look at it before you call a UI change done.

## Where things live

- `~/.config/ready-room/config.json`: settings. The app re-reads the file when it changes.
- Other app state is in `~/.config/ready-room/` too: tasks, Dax's session, and away mission cards.
- Dax's folder (`dax.workdir`, `~/repos/dax` by default) is hers. Ready Room never writes her `settings.json`. Anything she may use without asking goes to her runs as `--allowedTools`, from the config.
- Ready Room's own tools for Dax are served over MCP on 127.0.0.1, with a bearer token per run.

## How to work

- Find the cause before you fix anything. Every fix starts with a test that fails without it.
- Keep files small and focused, and comments short.
- Keep Josh's earlier choices, like labels, names and layout. If a change would reverse one, ask him about it separately.
- Connector tool names look like `mcp__claude_ai_<Server>__<tool>`. Check a name against a live run's tools before you add it to an allow list. Read-only tools only; a test keeps write tools off the list.
- Branch from `main` and open a pull request. Never push to `main` or merge a pull request yourself.
- Commit messages: `<type>: <description>`, where type is one of feat, fix, refactor, docs, test or chore.

## Repo skills

`.claude/skills/` holds skills for Claude Code. They're plain Markdown, so any agent can read them:
- `ready-room-dev`: points here.
- `lcars-overlay-windows`: how the overlay windows behave.
