---
name: ready-room-dev
description: Use before changing Ready Room's code, tests, renders or install, including when Dax or another agent is asked to update the app. Covers how to build, test, check CI, render panels and install it, where its state lives, and the rules for its pull requests.
---

# Ready Room development

Read `AGENTS.md` at the repo root first and follow it. It's shared with agents other than Claude.

In short:
1. Write a failing test, then make it pass, then run `bash tests/run.sh`.
2. Run the CI compile and check for SwiftUI macros, as `AGENTS.md` describes.
3. For UI changes, render the panels with `tools/comms` and look at the crop.
4. Open a pull request from a branch. Don't merge it.
5. Run `./install.sh </dev/null` only when Josh wants to try the change. It restarts Ready Room.
