import Foundation

/// Keeps a Slack page that WebKit parks in its back/forward cache from holding Slack's IndexedDB.
///
/// Switching workspaces navigates the page, and WebKit freezes the old page in the back/forward
/// cache with its IndexedDB transactions still open. The new page's boot then reads the same
/// `reduxPersistence` store and waits behind the frozen transaction forever: Slack stays on its
/// blank shell until the app relaunches. So when the page is parked (`pagehide` with
/// `persisted`), this aborts its open transactions and closes its connections, and if WebKit ever
/// restores that page (`pageshow` with `persisted`), it reloads it, since its database is gone.
enum SlackPageCache {
    static let script = """
    (() => {
      const w = window;
      if (w.__readyRoomPageCache || !w.indexedDB || !w.IDBDatabase) return;
      w.__readyRoomPageCache = true;
      const dbs = new Set();
      const txs = new Set();
      let released = false;
      const origOpen = w.indexedDB.open;
      w.indexedDB.open = function () {
        const req = origOpen.apply(this, arguments);
        req.addEventListener('success', () => {
          const db = req.result;
          if (released) { try { db.close(); } catch (e) {} return; }
          dbs.add(db);
        });
        return req;
      };
      const origTx = w.IDBDatabase.prototype.transaction;
      w.IDBDatabase.prototype.transaction = function () {
        const tx = origTx.apply(this, arguments);
        if (released) { try { tx.abort(); } catch (e) {} return tx; }
        dbs.add(this);
        txs.add(tx);
        const done = () => txs.delete(tx);
        tx.addEventListener('complete', done);
        tx.addEventListener('abort', done);
        tx.addEventListener('error', done);
        return tx;
      };
      w.addEventListener('pagehide', (e) => {
        if (!e.persisted) return;
        released = true;
        txs.forEach((tx) => { try { tx.abort(); } catch (err) {} });
        txs.clear();
        dbs.forEach((db) => { try { db.close(); } catch (err) {} });
        dbs.clear();
      });
      w.addEventListener('pageshow', (e) => {
        if (e.persisted && released) w.location.reload();
      });
    })();
    """
}
