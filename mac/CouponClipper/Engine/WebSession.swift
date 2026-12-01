import Foundation
import WebKit

/// The store website, loaded in WebKit with a persistent cookie store, so you sign in once.
///
/// Kroger's edge firewall resets plain HTTP clients, but requests made from the page itself pass. So the
/// app opens the coupons page, lets the site's own code make its first coupon request, copies that
/// request's `x-*` headers (store, location, session), and then calls the same internal coupon API with
/// `fetch` from inside the page — exactly what the CLI does with Playwright.
@MainActor
final class WebSession: NSObject, WKNavigationDelegate {
    enum SignIn: Equatable { case signedIn, signedOut, unknown, blocked }

    struct Response {
        let status: Int
        let body: String
        var json: [String: Any]? {
            (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
        }
    }

    let webView: WKWebView
    private(set) var store: Store

    init(store: Store) {
        self.store = store
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.addUserScript(
            WKUserScript(source: Self.captureScript, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    func switchTo(_ store: Store) { self.store = store }

    // MARK: Pages

    func load(_ url: URL) { webView.load(URLRequest(url: url)) }

    var currentURL: URL? { webView.url }

    /// Opens the coupons page and waits until it shows whether you are signed in and the site has made
    /// its own coupon request. Retries through the firewall's intermittent resets, like the CLI.
    func openCoupons() async throws -> SignIn {
        for attempt in 0..<4 {
            load(store.couponsURL)
            try await Task.sleep(for: .seconds(2))
            let deadline = Date().addingTimeInterval(40)
            var state = SignIn.unknown
            while Date() < deadline {
                try Task.checkCancellation()
                await dismissCookieBanner()
                state = await signInState()
                if state == .signedOut || state == .blocked { return state }
                if state == .signedIn, await !atlasHeaders().isEmpty { return .signedIn }
                try await Task.sleep(for: .seconds(1))
            }
            if state == .signedIn { return .signedIn }
            if attempt < 3 { try await Task.sleep(for: .seconds(3)) }
        }
        return .unknown
    }

    /// Signed-in coupon cards show Clip/Unclip; signed out shows "Sign In To Clip".
    func signInState() async -> SignIn {
        let js = """
        (() => {
          const t = (document.title || '') + ' ' + ((document.body && document.body.innerText) || '').slice(0, 400);
          if (/Access Denied/i.test(t)) return 'blocked';
          const s = Array.from(document.querySelectorAll('.CouponActionButton')).map(b => (b.innerText || '').trim());
          if (s.some(x => x === 'Clip' || x === 'Unclip')) return 'in';
          if (s.includes('Sign In To Clip')) return 'out';
          return 'unknown';
        })()
        """
        switch (try? await webView.evaluateJavaScript(js)) as? String {
        case "in": return .signedIn
        case "out": return .signedOut
        case "blocked": return .blocked
        default: return .unknown
        }
    }

    private func dismissCookieBanner() async {
        _ = try? await webView.evaluateJavaScript("""
        (() => {
          const b = document.querySelector('#onetrust-reject-all-handler, #close-pc-btn-handler');
          if (b && b.offsetParent !== null) { b.click(); return true; }
          return false;
        })()
        """)
    }

    // MARK: Coupon API

    func atlasHeaders() async -> [String: String] {
        ((try? await webView.evaluateJavaScript("JSON.stringify(window.__ccAtlas || {})")) as? String)
            .flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: String] } ?? [:]
    }

    func get(_ path: String, headers: [String: String], attempts: Int = 3) async throws -> Response {
        var last = Response(status: 0, body: "")
        for _ in 0..<attempts {
            last = try await fetch(path, method: "GET", headers: headers, body: nil)
            if last.status == 200 { return last }
            try await Task.sleep(for: .seconds(2))
        }
        return last
    }

    func post(_ path: String, headers: [String: String], form: String) async throws -> Response {
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded"
        return try await fetch(path, method: "POST", headers: h, body: form)
    }

    private func fetch(_ path: String, method: String, headers: [String: String], body: String?) async throws -> Response {
        var h = headers
        h["Accept"] = "application/json, text/plain, */*"
        var args: [String: Any] = ["u": path, "m": method, "h": h]
        args["b"] = body ?? NSNull()
        let js = """
        const init = {method: m, headers: h, credentials: 'include'};
        if (b !== null) init.body = b;
        try {
          const r = await fetch(u, init);
          return {status: r.status, body: await r.text()};
        } catch (e) {
          return {status: 0, body: String(e)};
        }
        """
        try Task.checkCancellation()
        let result = try await webView.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .page)
        let dict = result as? [String: Any] ?? [:]
        return Response(status: (dict["status"] as? NSNumber)?.intValue ?? 0, body: dict["body"] as? String ?? "")
    }

    // MARK: Account

    /// Signs out of the store on this Mac by removing its cookies and site data.
    func signOut() async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await WKWebsiteDataStore.default().dataRecords(ofTypes: types)
        let mine = records.filter { $0.displayName.contains(store.domain.components(separatedBy: ".")[0]) }
        await WKWebsiteDataStore.default().removeData(ofTypes: types, for: mine)
    }

    /// Records the `x-*` headers of the site's own first coupon-list GET (fetch or XHR).
    private static let captureScript = """
    (() => {
      if (window.__ccHooked) return; window.__ccHooked = true;
      window.__ccAtlas = window.__ccAtlas || {};
      const keep = (url, method, headers) => {
        try {
          if (Object.keys(window.__ccAtlas).length) return;
          if (!String(url).includes('savings-coupons') || String(method || 'GET').toUpperCase() !== 'GET') return;
          const out = {};
          const add = (k, v) => { if (String(k).toLowerCase().startsWith('x-')) out[String(k).toLowerCase()] = String(v); };
          if (headers instanceof Headers) headers.forEach((v, k) => add(k, v));
          else if (Array.isArray(headers)) headers.forEach(([k, v]) => add(k, v));
          else if (headers) Object.entries(headers).forEach(([k, v]) => add(k, v));
          if (Object.keys(out).length) window.__ccAtlas = out;
        } catch (e) {}
      };
      const of = window.fetch;
      window.fetch = function (input, init) {
        try {
          const req = input instanceof Request ? input : null;
          keep(req ? req.url : input, (init && init.method) || (req && req.method), (init && init.headers) || (req && req.headers));
        } catch (e) {}
        return of.apply(this, arguments);
      };
      const oo = XMLHttpRequest.prototype.open, os = XMLHttpRequest.prototype.setRequestHeader, osend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function (m, u) { this.__cc = {m, u, h: {}}; return oo.apply(this, arguments); };
      XMLHttpRequest.prototype.setRequestHeader = function (k, v) { if (this.__cc) this.__cc.h[k] = v; return os.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function () { if (this.__cc) keep(this.__cc.u, this.__cc.m, this.__cc.h); return osend.apply(this, arguments); };
    })();
    """

    // MARK: WKNavigationDelegate

    var onNavigate: ((URL?) -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onNavigate?(webView.url) }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { onNavigate?(webView.url) }
}
