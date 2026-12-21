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
- **The Unreads filter button has a stable selector.** The Activity inbox filter bar renders `ActivityFilterUnreadsButton` as `.p-activity_ia4_page__filter_bar--quick_filter` with `aria-label="Filter unreads"`, `aria-pressed="true|false"` and `p-activity_ia4_page__filter_bar--active` when selected. Clicking it runs Slack's own handler, and the change sticks (seen live).
- **`.p-unreads_toggle` is Home's switch, not Activity's.** It sits in Home's Unread Messages view (`/client/<team>`, no `activity-inbox`). The first two versions of the script treated it as a fallback for Activity and clicked it on Home.

## Live diagnosis (2026-12-21, second round)

The first two versions passed their tests and did nothing live. A temporary diagnostic posted what the script saw to the app log during one A → B → A switch. It showed three bugs in the script, not in Slack:

1. **Wrong control.** On Home, the script found `.p-unreads_toggle` and clicked it, changing Home's Unread Messages filter.
2. **State carried across views.** After that click, the script carried Home's "on" state into Activity, saw Activity's pill on All, and saved All as the user's choice.
3. **Fighting the user.** Holding that All, it restored whenever the pill disagreed, so when the user turned Unreads on, it clicked it back off within 400 ms.

It also confirmed that Slack opens Activity on All each time the Activity view mounts, in every workspace.

- **One workspace is an Enterprise Grid org, with an `E…` ID.** Team detection must match `/client/([TE][A-Z0-9]+)/`; `SlackWeb.countsScript` only matches `T…` (a pre-existing gap, not changed here).

## Approach: restore through Activity's own Unreads pill

A Ready Room-owned user script (`Sources/SlackActivityFilter.swift`, injected at document end) remembers the Unreads choice per Activity tab and clicks Activity's pill once when a view first appears showing something else.

- **Activity only.** It acts only on `/client/<T…|E…>/activity-inbox` routes and only on `.p-activity_ia4_page__filter_bar--quick_filter` (or `[aria-label="Filter unreads"][aria-pressed]`). It never targets `.p-unreads_toggle`, and it skips anything inside the Activity peek.
- **One decision per view.** A view is the route, the active tab (`data-qa="activity-saved-view-tab-<id>"`, defaulting to `all`) and the pill element. When one first appears, it is restored if it disagrees with the saved choice, and otherwise its state is noted. After that, a change seen in the same view is the user's choice and is saved. A state from another view is never saved.
- **Ready Room owns the preference.** `localStorage["readyRoom.activityUnreads.v2"]` holds `{ "<tab>": true|false }`. The `all` tab seeds from Slack's `activity_unreads_filter_all` the first time. The v1 key (wrongly set to All by the old script) is ignored.
- **Restores and saves are logged** as `slack activity restore|save …` through a `readyRoomActivityFilter` message handler, so the next live problem doesn't need a diagnostic build.
- **It fails open.** No pill, no route match, or a click Slack doesn't honor (it gives up after 5 ticks) all leave the page alone.

### Tests

`tests/SlackActivityFilterTests.swift`, with JavaScriptCore stubs. New tests reproduce the three live bugs:

- [x] `testSlackActivityFilterLeavesHomeUnreadsToggleAlone`
- [x] `testSlackActivityFilterHomeStateIsNotAChoice`
- [x] `testSlackActivityFilterNeverUndoesUserClick`
- [x] `testSlackActivityFilterKeepsTabsSeparate`
- [x] The earlier tests, moved to the v2 format. The `.p-unreads_toggle` fallback test is gone; the static check now asserts the script never names it.

### Verify

- [x] `bash tests/run.sh` → `all 822 tests passed`.
- [x] CI compile command.
- [x] Live: turn Unreads on in Activity once (the old script saved All), switch workspace, open Activity, switch back. Activity shows Unreads each time, and the log shows one `restore` per Activity visit. (Confirmed 2026-12-21: restores in Fleet and MacAdmins, then Fleet again.)
- [x] Home's Unread Messages filter is no longer changed.
- [ ] Choose All in Activity, switch away and back: All stays.
- [ ] Relaunch Ready Room: the choice survives.

## Alternatives considered

- **Keep one web view alive per workspace.** Preserves the whole workspace state, not just Activity, but each page is a full Slack client, the single-page design is deliberate, and intercepting the in-workspace switcher is invasive. Rejected.
- **Restore `activity_unreads_filter_all` before Slack boots.** Slack already has the value and does not re-read it on a workspace switch (the page stays mounted), so this would not fix the reported behavior. Rejected after checking Slack's bundle.
- **Per-workspace preference.** Not needed for the issue as reported, and Slack itself treats the Unreads filter as one global setting. The script follows Slack's model; per-team memory could be added later without changing the selector logic.

## Acceptance criteria

- Switching to another workspace and back keeps Activity on Unreads (or on All, if that was chosen).
- The choice survives a page reload and a Ready Room relaunch.
- The Activity peek toggle keeps its own Slack behavior.
- With the toggle absent or renamed, there is no visible effect and no error. Nothing loops.
