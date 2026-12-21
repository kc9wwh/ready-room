import Foundation
import JavaScriptCore

let slackPageCacheTests: [(String, () throws -> Void)] = [
    ("testSlackPageCacheReleasesDatabaseWhenParked", testSlackPageCacheReleasesDatabaseWhenParked),
    ("testSlackPageCacheKeepsDatabaseOnPlainUnload", testSlackPageCacheKeepsDatabaseOnPlainUnload),
    ("testSlackPageCacheReloadsRestoredPage", testSlackPageCacheReloadsRestoredPage),
]

/// A page with a stand-in IndexedDB: Slack opens `reduxPersistence` and starts a write.
private func parkedPageContext() -> JSContext {
    let ctx = JSContext()!
    ctx.evaluateScript("""
    var window = this;
    var handlers = {};
    window.addEventListener = (type, fn) => { (handlers[type] = handlers[type] || []).push(fn); };
    window.fire = (type, ev) => (handlers[type] || []).forEach((fn) => fn(ev));
    window.reloads = 0;
    window.location = { reload: () => { window.reloads += 1; } };
    const target = (o) => {
      o.listeners = {};
      o.addEventListener = (type, fn) => { (o.listeners[type] = o.listeners[type] || []).push(fn); };
      o.emit = (type) => (o.listeners[type] || []).forEach((fn) => fn({}));
      return o;
    };
    function IDBDatabase() { target(this); this.closed = false; }
    IDBDatabase.prototype.close = function () { this.closed = true; };
    IDBDatabase.prototype.transaction = function () {
      const tx = target({ aborted: false });
      tx.abort = () => { tx.aborted = true; tx.emit('abort'); };
      return tx;
    };
    window.IDBDatabase = IDBDatabase;
    window.indexedDB = { open: () => target({ result: new IDBDatabase() }) };
    """)
    ctx.evaluateScript(SlackPageCache.script)
    ctx.evaluateScript("""
    var req = window.indexedDB.open('reduxPersistence', 1);
    req.emit('success');
    var db = req.result;
    var tx = db.transaction(['reduxPersistenceStore'], 'readwrite');
    """)
    return ctx
}

private func js(_ ctx: JSContext, _ expr: String) -> JSValue { ctx.evaluateScript(expr) }

/// The freeze: a workspace switch parks the old page in WebKit's back/forward cache with its write
/// still open, and the new page's read of the same store never starts.
func testSlackPageCacheReleasesDatabaseWhenParked() {
    let ctx = parkedPageContext()
    js(ctx, "window.fire('pagehide', { persisted: true })")
    check(js(ctx, "tx.aborted").toBool(), "the parked page's open transaction is aborted")
    check(js(ctx, "db.closed").toBool(), "the parked page's connection is closed")
    js(ctx, "var late = db.transaction(['reduxPersistenceStore'], 'readwrite')")
    check(js(ctx, "late.aborted").toBool(), "a write started during pagehide is aborted too")
}

func testSlackPageCacheKeepsDatabaseOnPlainUnload() {
    let ctx = parkedPageContext()
    js(ctx, "window.fire('pagehide', { persisted: false })")
    check(!js(ctx, "tx.aborted").toBool(), "a page that is not cached finishes its write")
    check(!js(ctx, "db.closed").toBool(), "a page that is not cached keeps its connection")
}

func testSlackPageCacheReloadsRestoredPage() {
    let ctx = parkedPageContext()
    js(ctx, "window.fire('pageshow', { persisted: false })")
    check(js(ctx, "window.reloads").toInt32() == 0, "a fresh load never reloads")
    js(ctx, "window.fire('pagehide', { persisted: true })")
    js(ctx, "window.fire('pageshow', { persisted: true })")
    check(js(ctx, "window.reloads").toInt32() == 1, "a restored page without its database reloads")
}
