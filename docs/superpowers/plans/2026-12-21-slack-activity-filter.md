# Slack Activity Filter Across Workspace Switches Plan

**Issue:** In the Slack pane, Activity opens on **All activity** after a workspace switch, even though the last thing checked there was **Unreads**. Switching to another workspace and back loses the choice, so the filter has to be set again every time.

**Goal:** The last Activity filter choice (Unreads or All) comes back when returning to a workspace, after a page reload, and after Ready Room relaunches. A deliberate switch back to All is remembered too: the point is memory, not forcing Unreads.

## What the page does today

- `SlackModel` hosts one Slack Web page for every workspace (`SlackWeb.clientURL`) in a hidden probe window, and the dock re-hosts that same page (`Sources/SlackModel.swift`). Switching workspaces is a navigation of that one page, not a separate page per workspace.
- `SlackPageCache.script` handles the workspace switch's back/forward cache: it aborts the parked page's IndexedDB transactions and closes its connections on `pagehide`, and it reloads the page if WebKit restores it (`Sources/SlackPageCache.swift`).
- Nothing in Ready Room persists or restores UI state inside the page; the counts scripts only read (`SlackWeb.countsScript`, `SlackWeb.scrapeScript`).

## Validation (2026-12-21)

Checked against the code, the page's `localStorage` on disk (`~/Library/WebKit/com.github.kc9wwh.ready-room/WebsiteData/Default/<app.slack.com>/LocalStorage/localstorage.sqlite3`, key names and UI flags only), and Slack's cached client bundle:

- **Slack saves the filter globally in `localStorage`** as `activity_unreads_filter_all` (`true`/`false`), alongside `activity_unreads_filter_peek` for the peek view. Neither key has a team ID; every workspace shares one value.
- **The bundle explains the reset.** Slack's Activity page reads `activity_unreads_filter_all` only on its first mount (a `useRef` guard), gated on the `activity_unreads_filter_persistence` experiment. On a workspace switch the page stays mounted, so the guard blocks re-applying the stored value and the new workspace's per-view `filterUnreadsSelected` state shows All. Restoring the storage key before boot would not fix this, because Slack already has the right value and does not re-read it.
- **The Unreads filter button has a stable selector.** The new Activity inbox filter bar renders `ActivityFilterUnreadsButton` as `.p-activity_ia4_page__filter_bar--quick_filter` with `aria-label="Filter unreads"`, `aria-pressed="true|false"` and `p-activity_ia4_page__filter_bar--active` when selected. The older `.p-unreads_toggle` button (also with `aria-pressed`) is still used in other Activity surfaces; the script tries the new filter bar first and falls back to it. Clicking either runs Slack's own handler.
- **One workspace is an Enterprise Grid org, with an `E…` ID.** Team detection must match `/client/([TE][A-Z0-9]+)/`; `SlackWeb.countsScript` only matches `T…` (a pre-existing gap, not changed here).

## Approach: restore through Slack's own Unreads toggle

A Ready Room-owned user script, injected into Slack's page like `SlackWeb.splitProbeScript` and `SlackPageCache.script` are, remembers the user's filter choice and clicks Slack's Unreads toggle once when the Activity view disagrees with it.

Why this shape:

- **Ready Room owns the preference.** `localStorage["readyRoom.activityUnreads.v1"]` holds `true`/`false`, never message content or tokens, and Slack never overwrites it. On first run, with no Ready Room key, it seeds from Slack's existing `activity_unreads_filter_all` value so an existing choice carries over.
- **Restoring is a click on Slack's own control**, so Slack's view state, counts and read markers stay in charge. No Slack-owned storage is written.
- **It watches state instead of click events.** Polling the toggle every 400 ms (and on load) lets the script notice both the toggle button and other Slack paths like "Show all activity". A change not caused by its own restore is saved as the user's choice, so choosing All is remembered too.
- **It does not fight the user.** It restores once per workspace view, remembers which team it restored for, and resets when the toggle disappears or the team in the URL changes (covers `T…` and `E…` IDs). If Slack does not honor a click, it stops after a few ticks rather than retrying forever.
- **The Activity peek toggle is ignored**, since Slack keeps that as its own preference (`activity_unreads_filter_peek`).
- **It fails open.** If Slack renames or restructures the toggle, the script does nothing and throws nothing.

### Task 1: The script (`Sources/SlackActivityFilter.swift`) — done

- [x] `SlackActivityFilter.script`, injected at document end in `makeWebView()` (`Sources/SlackModel.swift`), `forMainFrameOnly: true`.
- [x] Preference key `readyRoom.activityUnreads.v1`; seeds from `activity_unreads_filter_all` when absent.
- [x] Find the visible Activity Unreads button: `.p-activity_ia4_page__filter_bar--quick_filter` (new inbox filter bar), then `[aria-label="Filter unreads"][aria-pressed]`, then `.p-unreads_toggle`, then `[aria-label="Unreads"][aria-pressed]`; exclude elements inside the Activity peek view.
- [x] Save any observed change that is not the script's own restore; restore when current state differs from the saved choice, once per team/visit.
- [x] Handle `T…` and `E…` team IDs; clear state when the toggle unmounts or the team changes.

### Task 2: Wire into the page — done

- [x] Add `SlackActivityFilter.script` as a `WKUserScript` at `.atDocumentEnd`, next to `SlackWeb.splitProbeScript`.
- [x] No config key and no new UI.

### Task 3: Tests — done

`tests/SlackActivityFilterTests.swift` runs the script in `JavaScriptCore` with a stubbed Slack page, as `SlackPageCacheTests` does. Registered in `tests/main.swift`; source listed in `tests/run.sh`.

- [x] `testSlackActivityFilterSavesUserChoice`
- [x] `testSlackActivityFilterRestoresAfterWorkspaceSwitch`
- [x] `testSlackActivityFilterKeepsAllChoice`
- [x] `testSlackActivityFilterIgnoresPeekToggle`
- [x] `testSlackActivityFilterFailsOpen`
- [x] `testSlackActivityFilterRestoresOnce`
- [x] `testSlackActivityFilterAcceptsEnterpriseTeam`
- [x] `testSlackActivityFilterSeedsFromSlackKey`
- [x] `testSlackModelInjectsActivityFilter`

### Task 4: Verify

- [x] `bash tests/run.sh` → `all 819 tests passed`.
- [x] `swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name ReadyRoom Sources/*.swift -o build/ReadyRoom`.
- [ ] Live, with two workspaces: set Unreads in A, switch to B, switch back to A. Activity is on Unreads, with no flicker or repeated clicks.
- [ ] Choose All in one workspace, switch away and back: All stays.
- [ ] Close and reopen the dock, and relaunch Ready Room: the choice survives.
- [ ] Slack still updates its counts and read state after a restore (Activity badge and SLACK pill behave as before).

## Alternatives considered

- **Keep one web view alive per workspace.** Preserves the whole workspace state, not just Activity, but each page is a full Slack client, the single-page design is deliberate, and intercepting the in-workspace switcher is invasive. Rejected.
- **Restore `activity_unreads_filter_all` before Slack boots.** Slack already has the value and does not re-read it on a workspace switch (the page stays mounted), so this would not fix the reported behavior. Rejected after checking Slack's bundle.
- **Per-workspace preference.** Not needed for the issue as reported, and Slack itself treats the Unreads filter as one global setting. The script follows Slack's model; per-team memory could be added later without changing the selector logic.

## Acceptance criteria

- Switching to another workspace and back keeps Activity on Unreads (or on All, if that was chosen).
- The choice survives a page reload and a Ready Room relaunch.
- The Activity peek toggle keeps its own Slack behavior.
- With the toggle absent or renamed, there is no visible effect and no error. Nothing loops.
