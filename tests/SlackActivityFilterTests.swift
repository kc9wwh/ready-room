import Foundation
import JavaScriptCore

let slackActivityFilterTests: [(String, () throws -> Void)] = [
    ("testSlackActivityFilterSavesUserChoice", testSlackActivityFilterSavesUserChoice),
    ("testSlackActivityFilterRestoresAfterWorkspaceSwitch", testSlackActivityFilterRestoresAfterWorkspaceSwitch),
    ("testSlackActivityFilterKeepsAllChoice", testSlackActivityFilterKeepsAllChoice),
    ("testSlackActivityFilterIgnoresPeekToggle", testSlackActivityFilterIgnoresPeekToggle),
    ("testSlackActivityFilterFailsOpen", testSlackActivityFilterFailsOpen),
    ("testSlackActivityFilterRestoresOnce", testSlackActivityFilterRestoresOnce),
    ("testSlackActivityFilterAcceptsEnterpriseTeam", testSlackActivityFilterAcceptsEnterpriseTeam),
    ("testSlackActivityFilterSeedsFromSlackKey", testSlackActivityFilterSeedsFromSlackKey),
    ("testSlackActivityFilterFallsBackToLegacyToggle", testSlackActivityFilterFallsBackToLegacyToggle),
    ("testSlackModelInjectsActivityFilter", testSlackModelInjectsActivityFilter),
]

private let prefKey = "readyRoom.activityUnreads.v1"

/// A stand-in Slack page: a localStorage map, a location path, and toggle elements whose clicks
/// flip `aria-pressed` the way Slack's own button does.
private func activityContext() -> JSContext {
    let ctx = JSContext()!
    ctx.evaluateScript("""
    var window = this;
    window.setInterval = (fn) => { window.__tick = fn; return 1; };
    window.localStorage = (() => {
      const m = {};
      return {
        getItem: (k) => Object.prototype.hasOwnProperty.call(m, k) ? m[k] : null,
        setItem: (k, v) => { m[k] = String(v); },
        removeItem: (k) => { delete m[k]; }
      };
    })();
    window.location = { pathname: '/client/T123' };
    window.getComputedStyle = () => ({ display: 'block', visibility: 'visible', opacity: '1' });
    window.peek = { className: 'activityPeekView' };
    window.makeToggle = (selected, opts) => {
      const el = {
        attrs: { 'aria-pressed': selected ? 'true' : 'false' },
        clicks: 0,
        peek: !!(opts && opts.peek),
        getAttribute: (k) => { return Object.prototype.hasOwnProperty.call(el.attrs, k) ? el.attrs[k] : null; },
        setAttribute: (k, v) => { el.attrs[k] = String(v); },
        classList: {
          contains: (c) => (c === 'p-unreads_toggle--selected' || c === 'p-activity_ia4_page__filter_bar--active')
            && el.attrs['aria-pressed'] === 'true'
        },
        getBoundingClientRect: () => el.visible === false ? { width: 0, height: 0 } : { width: 90, height: 26 },
        closest: (sel) => (el.peek && sel.indexOf('activityPeek') >= 0) ? window.peek : null,
        click: () => {
          el.clicks += 1;
          el.attrs['aria-pressed'] = el.attrs['aria-pressed'] === 'true' ? 'false' : 'true';
        }
      };
      return el;
    };
    window.toggles = [];
    window.setToggles = (arr) => { window.toggles = arr; };
    window.toggleSelector = '.p-activity_ia4_page__filter_bar--quick_filter';
    document = {
      querySelectorAll: (sel) => (sel === window.toggleSelector ? window.toggles : [])
    };
    """)
    return ctx
}

private func js(_ ctx: JSContext, _ expr: String) -> JSValue { ctx.evaluateScript(expr) }
private func tick(_ ctx: JSContext) { js(ctx, "window.__tick()") }
private func install(_ ctx: JSContext) {
    js(ctx, SlackActivityFilter.script)
    check(ctx.exception == nil, "script runs cleanly: \(String(describing: ctx.exception))")
}
private func pressed(_ ctx: JSContext) -> Bool { js(ctx, "window.toggles[0].attrs['aria-pressed']").toString() == "true" }
private func clicks(_ ctx: JSContext) -> Int { Int(js(ctx, "window.toggles[0].clicks").toInt32()) }

func testSlackActivityFilterSavesUserChoice() {
    let ctx = activityContext()
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    install(ctx)
    check(clicks(ctx) == 0, "an unknown preference restores nothing on first sight")
    check(js(ctx, "window.localStorage.getItem('\(prefKey)')").isNull, "no preference is written before a click")

    js(ctx, "window.toggles[0].click()")
    tick(ctx)
    check(js(ctx, "window.localStorage.getItem('\(prefKey)')").toString() == "true",
          "choosing Unreads saves the preference")

    js(ctx, "window.toggles[0].click()")
    tick(ctx)
    check(js(ctx, "window.localStorage.getItem('\(prefKey)')").toString() == "false",
          "choosing All saves the preference too")
    check(clicks(ctx) == 2, "the script adds no clicks of its own")
}

func testSlackActivityFilterRestoresAfterWorkspaceSwitch() {
    let ctx = activityContext()
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'true')")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    install(ctx)
    check(clicks(ctx) == 1 && pressed(ctx), "Activity opens on All and is switched to Unreads once")

    js(ctx, "window.location.pathname = '/client/TB456'")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    tick(ctx)
    check(clicks(ctx) == 1 && pressed(ctx), "switching to workspace B restores Unreads there too")

    js(ctx, "window.location.pathname = '/client/T123'")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    tick(ctx)
    check(clicks(ctx) == 1 && pressed(ctx), "coming back to workspace A restores Unreads again")
}

func testSlackActivityFilterKeepsAllChoice() {
    let ctx = activityContext()
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'false')")
    js(ctx, "window.setToggles([window.makeToggle(true)])")
    install(ctx)
    check(clicks(ctx) == 1 && !pressed(ctx), "a remembered All choice turns Unreads off")
}

func testSlackActivityFilterIgnoresPeekToggle() {
    let ctx = activityContext()
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'true')")
    js(ctx, "window.setToggles([window.makeToggle(false, { peek: true })])")
    install(ctx)
    tick(ctx)
    check(clicks(ctx) == 0, "the Activity peek's toggle is not part of the page preference")
}

func testSlackActivityFilterFailsOpen() {
    let ctx = activityContext()
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'true')")
    install(ctx)
    tick(ctx)
    check(ctx.exception == nil, "no Activity view is harmless: \(String(describing: ctx.exception))")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    js(ctx, "window.toggles[0].visible = false")
    tick(ctx)
    check(clicks(ctx) == 0, "an invisible toggle is left alone")
}

func testSlackActivityFilterRestoresOnce() {
    let ctx = activityContext()
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'true')")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    install(ctx)
    for _ in 0..<6 { tick(ctx) }
    check(clicks(ctx) == 1, "repeated ticks never click the toggle again")
    check(pressed(ctx), "Unreads stays selected")
}

func testSlackActivityFilterAcceptsEnterpriseTeam() {
    let ctx = activityContext()
    js(ctx, "window.location.pathname = '/client/E0B4USDSL2U'")
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'true')")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    install(ctx)
    check(clicks(ctx) == 1 && pressed(ctx), "an Enterprise Grid E… team restores Unreads")
}

func testSlackActivityFilterSeedsFromSlackKey() {
    let ctx = activityContext()
    js(ctx, "window.localStorage.setItem('activity_unreads_filter_all', 'true')")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    install(ctx)
    check(clicks(ctx) == 1 && pressed(ctx), "an existing Slack Unreads choice carries over on first run")
    check(js(ctx, "window.localStorage.getItem('\(prefKey)')").toString() == "true",
          "the carried-over choice is saved under Ready Room's own key")
}

func testSlackActivityFilterFallsBackToLegacyToggle() {
    let ctx = activityContext()
    js(ctx, "window.toggleSelector = '.p-unreads_toggle'")
    js(ctx, "window.localStorage.setItem('\(prefKey)', 'true')")
    js(ctx, "window.setToggles([window.makeToggle(false)])")
    install(ctx)
    check(clicks(ctx) == 1 && pressed(ctx), "the older .p-unreads_toggle still restores Unreads")
}

func testSlackModelInjectsActivityFilter() throws {
    let model = try String(contentsOfFile: "Sources/SlackModel.swift", encoding: .utf8)
    let script = try String(contentsOfFile: "Sources/SlackActivityFilter.swift", encoding: .utf8)
    check(script.contains(".p-activity_ia4_page__filter_bar--quick_filter"),
          "the script targets the new Activity inbox quick filter")
    check(script.contains(".p-unreads_toggle"),
          "the script keeps the older Activity toggle as a fallback")
    check(script.contains("aria-pressed"), "the script reads the toggle's pressed state")
    guard let start = model.range(of: "private func makeWebView()")?.lowerBound,
          let end = model.range(of: "private func updateFromPage", range: start..<model.endIndex)?.lowerBound else {
        check(false, "makeWebView is still in SlackModel.swift")
        return
    }
    let make = String(model[start..<end])
    check(make.contains("SlackActivityFilter.script"), "the page injects the Activity filter script")
    check(make.contains("SlackActivityFilter.script, injectionTime: .atDocumentEnd"),
          "the script runs at document end, once the app shell is up")
}
