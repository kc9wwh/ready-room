import Foundation

/// Remembers whether Slack's Activity view is filtered to Unreads and restores it each time
/// Activity opens, which Slack itself does not do after a workspace switch.
///
/// Slack opens Activity on All whenever the view mounts. This script works only on the Activity
/// route (`/client/<team>/activity-inbox`) and only with Activity's own Unreads pill
/// (`.p-activity_ia4_page__filter_bar--quick_filter`, `aria-pressed`). Home's Unreads switch
/// (`.p-unreads_toggle`) is a different control and is never touched.
///
/// Each view (route, active tab and pill element) is handled once: when it first appears, the
/// pill is clicked if it disagrees with the remembered choice. After that, a change seen in the
/// same view is the user's choice and is saved. A state carried in from another view never is.
/// Choices are kept per Activity tab in Ready Room's own `localStorage` key; the All tab starts
/// from Slack's `activity_unreads_filter_all` the first time.
enum SlackActivityFilter {
    static let messageName = "readyRoomActivityFilter"

    static let script = """
    (() => {
      if (window.__readyRoomActivityFilter) return;
      window.__readyRoomActivityFilter = true;
      const KEY = 'readyRoom.activityUnreads.v2';
      const SLACK_KEY = 'activity_unreads_filter_all';
      const TICK_MS = 400;
      const PENDING_TICKS = 5;
      const ROUTE = /^[/]client[/]([TE][A-Z0-9]+)[/]activity-inbox(?:[/]|$)/;
      const PILLS = [
        '.p-activity_ia4_page__filter_bar--quick_filter[aria-pressed]',
        '.p-activity_ia4_page__filter_bar--quick_filter',
        '[aria-label="Filter unreads"][aria-pressed]'
      ];
      const TAB = '.c-tabs__tab--active[data-qa^="activity-saved-view-tab-"]';
      const store = () => { try { return window.localStorage; } catch (e) { return null; } };
      const load = () => {
        const s = store();
        if (!s) return {};
        try {
          const v = JSON.parse(s.getItem(KEY) || 'null');
          if (v && typeof v === 'object') return v;
        } catch (e) {}
        const seeded = {};
        try {
          const slack = s.getItem(SLACK_KEY);
          if (slack === 'true' || slack === 'false') seeded.all = slack === 'true';
        } catch (e) {}
        return seeded;
      };
      const saved = load();
      const persist = () => {
        const s = store();
        if (!s) return;
        try { s.setItem(KEY, JSON.stringify(saved)); } catch (e) {}
      };
      if (saved.all !== undefined) persist();
      const report = (event, tab, value) => {
        try {
          const h = window.webkit && window.webkit.messageHandlers
            && window.webkit.messageHandlers.\(messageName);
          if (h) h.postMessage(event + ' tab=' + tab + ' unreads=' + value);
        } catch (e) {}
      };
      const visible = (el) => {
        try {
          const r = el.getBoundingClientRect();
          if (r.width <= 0 || r.height <= 0) return false;
          const cs = getComputedStyle(el);
          return cs.display !== 'none' && cs.visibility !== 'hidden' && cs.opacity !== '0';
        } catch (e) { return true; }
      };
      const inPeek = (el) => {
        try {
          return !!(el.closest && el.closest('[class*="activityPeek"], .p-activity_ia4_page--peek'));
        } catch (e) { return false; }
      };
      const all = (sel) => { try { return Array.from(document.querySelectorAll(sel)); } catch (e) { return []; } };
      const pill = () => {
        for (const sel of PILLS) {
          const els = all(sel).filter((el) => visible(el) && !inPeek(el));
          if (els.length) return els[0];
        }
        return null;
      };
      const tab = () => {
        const el = all(TAB)[0];
        const qa = el && el.getAttribute ? el.getAttribute('data-qa') || '' : '';
        return qa ? qa.replace('activity-saved-view-tab-', '') : 'all';
      };
      const pressed = (el) => {
        const v = el.getAttribute ? el.getAttribute('aria-pressed') : null;
        if (v === 'true' || v === 'false') return v === 'true';
        const c = el.classList;
        return !!(c && c.contains && c.contains('p-activity_ia4_page__filter_bar--active'));
      };
      let view = null;
      const check = () => {
        const path = (location.pathname || '');
        const el = ROUTE.test(path) ? pill() : null;
        if (!el) { view = null; return; }
        const t = tab();
        const key = path + '|' + t;
        if (!view || view.key !== key || view.el !== el) view = { key, el, tab: t, last: null, pending: 0 };
        const now = pressed(el);
        const want = saved[t];
        if (view.pending > 0) {
          view.pending -= 1;
          if (now === want || view.pending === 0) { view.pending = 0; view.last = now; }
          return;
        }
        if (view.last === null) {
          if (typeof want === 'boolean' && now !== want) {
            view.pending = PENDING_TICKS;
            report('restore', t, want);
            try { el.click(); } catch (e) {}
            return;
          }
          view.last = now;
          return;
        }
        if (now !== view.last) {
          view.last = now;
          saved[t] = now;
          persist();
          report('save', t, now);
        }
      };
      setInterval(check, TICK_MS);
      check();
    })()
    """
}
