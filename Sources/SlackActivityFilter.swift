import Foundation

/// Remembers whether Slack's Activity view is filtered to Unreads and restores it when Slack
/// resets the view, as it does on a workspace switch.
///
/// Slack stores the choice globally in `activity_unreads_filter_all` but only applies it on the
/// first mount of its Activity page; after a workspace switch the per-workspace view state wins
/// and shows All. This script watches the Unreads filter button (the new Activity inbox filter
/// bar's quick filter, or the older `.p-unreads_toggle`, both with `aria-pressed`) and clicks it
/// once when the view disagrees with the remembered choice. The preference lives in its own
/// `localStorage` key, so Slack never overwrites it, and falls back to Slack's key on first run so
/// an existing choice carries over.
enum SlackActivityFilter {
    static let script = """
    (() => {
      if (window.__readyRoomActivityFilter) return;
      window.__readyRoomActivityFilter = true;
      const KEY = 'readyRoom.activityUnreads.v1';
      const SLACK_KEY = 'activity_unreads_filter_all';
      const TICK_MS = 400;
      const PENDING_TICKS = 5;
      const local = () => { try { return window.localStorage; } catch (e) { return null; } };
      const readBool = (key) => {
        const s = local();
        if (!s) return null;
        try {
          const v = s.getItem(key);
          return v === 'true' ? true : v === 'false' ? false : null;
        } catch (e) { return null; }
      };
      const write = (v) => {
        const s = local();
        if (!s) return;
        try { s.setItem(KEY, v ? 'true' : 'false'); } catch (e) {}
      };
      const team = () => {
        const m = (location.pathname || '').match(/client[/]([TE][A-Z0-9]+)/);
        return m ? m[1] : '';
      };
      const visible = (el) => {
        try {
          if (!el || !el.getBoundingClientRect) return false;
          const r = el.getBoundingClientRect();
          if (r.width <= 0 || r.height <= 0) return false;
          const cs = getComputedStyle(el);
          return cs.display !== 'none' && cs.visibility !== 'hidden' && cs.opacity !== '0';
        } catch (e) { return true; }
      };
      const SELECTORS = [
        '.p-activity_ia4_page__filter_bar--quick_filter',
        '[aria-label="Filter unreads"][aria-pressed]',
        '.p-unreads_toggle',
        '[aria-label="Unreads"][aria-pressed]'
      ];
      const candidates = () => {
        let els = [];
        for (const sel of SELECTORS) {
          try { els = Array.from(document.querySelectorAll(sel)); } catch (e) { els = []; }
          if (els.length) break;
        }
        return els.filter((el) => visible(el) && !(el.closest && el.closest('[class*="activityPeek"]')));
      };
      const selected = (el) => {
        const pressed = el.getAttribute ? el.getAttribute('aria-pressed') : null;
        if (pressed === 'true') return true;
        if (pressed === 'false') return false;
        const cls = el.classList;
        return !!(cls && cls.contains && (cls.contains('p-activity_ia4_page__filter_bar--active')
          || cls.contains('p-unreads_toggle--selected')));
      };
      let own = readBool(KEY);
      let saved = own !== null ? own : readBool(SLACK_KEY);
      if (own === null && saved !== null) write(saved);
      let currentTeam = null;
      let lastSeen = null;
      let restoredTeam = null;
      let pending = null;
      const check = () => {
        const t = team();
        if (t !== currentTeam) {
          currentTeam = t;
          lastSeen = null;
          restoredTeam = null;
          pending = null;
        }
        const el = candidates()[0];
        if (!el) {
          lastSeen = null;
          restoredTeam = null;
          pending = null;
          return;
        }
        const now = selected(el);
        if (pending) {
          if (pending.team !== t) { pending = null; }
          else if (now === saved) { pending = null; lastSeen = now; restoredTeam = t; return; }
          else if (++pending.ticks > PENDING_TICKS) { pending = null; lastSeen = now; restoredTeam = t; return; }
          else { return; }
        }
        if (saved !== null && now !== saved && restoredTeam !== t) {
          restoredTeam = t;
          pending = { team: t, ticks: 0 };
          try { el.click(); } catch (e) {}
          return;
        }
        if (lastSeen !== null && now !== lastSeen) {
          saved = now;
          write(saved);
          restoredTeam = t;
        }
        lastSeen = now;
      };
      setInterval(check, TICK_MS);
      check();
    })()
    """
}
