import SwiftUI
import WebKit

extension Service {
    var page: URL? {
        switch self {
        case .duet: URL(string: "https://claude.ai/settings/usage")
        case .gemini: URL(string: "https://gemini.google.com/usage")
        case .muse: URL(string: "https://muse.ai/")
        case .grok: URL(string: "https://cursor.com/dashboard")
        default: nil
        }
    }

    /// Where the sign-in window starts. Gemini's own page opens a chat, so begin at Google's sign-in, which leads back.
    var signInPage: URL? {
        guard self == .gemini, let page else { return page }
        return URL(string: "https://accounts.google.com/ServiceLogin")?.appending(queryItems: [URLQueryItem(name: "continue", value: page.absoluteString)])
    }
}

extension Service {
    /// Sites that remember who is signed in to this tool's window. Other tools keep their own sign-ins.
    var sites: [String] {
        switch self {
        case .duet: ["claude.ai"]
        case .gemini: ["google.com", "youtube.com"]
        case .muse: ["muse.ai"]
        case .grok: ["cursor.com", "cursor.sh"]
        default: []
        }
    }

    /// Without this, signing in again would go straight back to the same account.
    @MainActor static func signOut(_ service: Service, from store: WKWebsiteDataStore = .default()) async {
        guard !service.sites.isEmpty else { return }
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types).filter { service.sites.contains($0.displayName) }
        await store.removeData(ofTypes: types, for: records)
    }
}

@MainActor private func browser(_ store: WKWebsiteDataStore, _ config: WKWebViewConfiguration = WKWebViewConfiguration()) -> WKWebView {
    config.websiteDataStore = store
    config.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
    return WKWebView(frame: .zero, configuration: config)
}

struct WebResult {
    let reading: Reading
    var account: Int?
    var action: String?
}

@MainActor final class WebOperation {
    private var token = 0
    private var pending: CheckedContinuation<String, Error>?
    private var navigation: AnyObject?

    func begin(_ callback: CheckedContinuation<String, Error>, navigation: AnyObject? = nil) -> Int {
        precondition(pending == nil)
        token += 1
        pending = callback
        self.navigation = navigation
        return token
    }

    func finish(_ id: Int, _ result: Result<String, Error>) {
        guard token == id else { return }
        let callback = pending
        pending = nil
        navigation = nil
        callback?.resume(with: result)
    }

    func navigationStarted(_ load: AnyObject) {
        if navigation != nil { navigation = load }
    }

    func navigationEnded(_ load: AnyObject?, error: Error? = nil) {
        guard let navigation, navigation === load else { return }
        if let error {
            if (error as NSError).code != NSURLErrorCancelled { fail(.web) }
        } else { finish(token, .success("")) }
    }

    func waitForChallenge(timeout: Duration = .seconds(10), probe: (Int) throws -> Void) async throws {
        let deadline = ContinuousClock.now + timeout
        let timer = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            if !Task.isCancelled { fail(.challenge) }
        }
        defer { timer.cancel() }
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            let answer: String = try await withCheckedThrowingContinuation { callback in
                let id = begin(callback)
                do { try probe(id) } catch { finish(id, .failure(error)) }
            }
            if answer == "clear" { return }
            try await Task.sleep(until: min(deadline, .now + .milliseconds(250)), clock: .continuous)
        }
        throw Failure.challenge
    }

    func fail(_ issue: Failure) { finish(token, .failure(issue)) }
}

@MainActor final class Web: NSObject, WKNavigationDelegate, WebSource {
    private let view: WKWebView
    private let panel = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 4, height: 4),
                                 styleMask: .borderless, backing: .buffered, defer: false)
    private let operation = WebOperation()
    private var stopped: Failure?
    private let page: URL
    let service: Service

    init(_ service: Service, page: URL, store: WKWebsiteDataStore = .default()) {
        view = browser(store)
        self.service = service
        self.page = page
        super.init()
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.contentView = view
        panel.orderBack(nil)
        view.navigationDelegate = self
    }

    func read(account: Int, action: String?, renew: Bool) async throws -> WebResult {
        let timer = Task {
            try await Task.sleep(for: .seconds(45))
            stop(.timeout)
        }
        defer {
            timer.cancel()
            view.stopLoading()
            view.navigationDelegate = nil
            panel.orderOut(nil)
            panel.contentView = nil
        }
        return try await withTaskCancellationHandler {
            try await navigate(URL(string: "/robots.txt", relativeTo: page)!.absoluteURL)
            return try await Self.recovering(renew: renew) { try await self.usage(account, action) } load: {
                try await self.navigate(self.page)
                try await self.waitForChallenge()
            }
        } onCancel: { Task { @MainActor in self.stop(.web) } }
    }

    /// Loads the real page at most once, so the site can clear a challenge or renew an expired session.
    static func recovering<T>(renew: Bool, pause: Duration = .seconds(3), _ attempt: () async throws -> T,
                              load: () async throws -> Void) async throws -> T {
        do { return try await attempt() }
        catch let issue as Failure where issue == .challenge || (renew && issue == .login) {
            try await load()
            do { return try await attempt() }
            catch Failure.login where renew {
                // Some sites renew the session just after the page has loaded.
                try await Task.sleep(for: pause)
                return try await attempt()
            }
        }
    }

    private func stop(_ reason: Failure) {
        stopped = reason
        operation.fail(reason)
    }

    private static let challenge = "document.querySelector('#challenge-running,#challenge-stage') || /Just a moment/i.test(document.title)"

    private func waitForChallenge() async throws {
        try await operation.waitForChallenge { token in
            if let stopped { throw stopped }
            view.evaluateJavaScript("!(\(Self.challenge))", in: nil, in: .defaultClient) { [weak self] result in
                guard let self else { return }
                // A redirect can destroy the JS context while the interstitial is clearing.
                let clear = !view.isLoading && (try? result.get()) as? Bool == true
                operation.finish(token, .success(clear ? "clear" : "waiting"))
            }
        }
    }

    private func navigate(_ url: URL) async throws {
        if let stopped { throw stopped }
        _ = try await withCheckedThrowingContinuation { callback in
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            guard let load = view.load(request) else { callback.resume(throwing: Failure.web); return }
            _ = operation.begin(callback, navigation: load)
        } as String
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if let navigation { operation.navigationStarted(navigation) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        operation.navigationEnded(navigation)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        operation.navigationEnded(navigation, error: error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        operation.navigationEnded(navigation, error: error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stop(.web) }

    private func request(_ paths: [String], body: String?, action: String?) async throws -> String {
        if let stopped { throw stopped }
        guard view.url?.scheme == "https", view.url?.host == page.host else { throw Failure.login }
        let script = """
        if (location.origin !== origin) return {status:401};
        if (\(Self.challenge))
          return {status:403,body:'cf-chl-'};
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 30000);
        const options = {credentials:'include',cache:'no-store',redirect:'manual',signal:controller.signal};
        if (payload) {
          options.method = 'POST';
          options.body = payload;
          options.headers = action ? {'Next-Action':action,Accept:'text/x-component','Content-Type':'text/plain;charset=UTF-8'}
                                   : {'Content-Type':'application/json'};
        }
        async function get(path) {
          const r = await fetch(path, options);
          return {status:r.status,type:r.type,body:await r.text()};
        }
        try {
          if (!batch) return await get(paths[0]);
          const rows = await Promise.all(paths.map(get));
          return rows.find(r=>r.status===403 || r.status===401 || r.type==='opaqueredirect')
              || {status:200,body:rows.filter(r=>r.status===200).map(r=>r.body).join('\\n')};
        } finally { clearTimeout(timer); }
        """
        let args: [String: Any] = ["origin": "https://" + page.host!, "paths": paths, "payload": body ?? "",
                                   "action": action ?? "", "batch": paths[0].hasPrefix("/_next/")]
        return try await withCheckedThrowingContinuation { callback in
            let token = operation.begin(callback)
            view.callAsyncJavaScript(script, arguments: args, in: nil, in: .defaultClient) { [weak self] result in
                guard let self else { return }
                guard case .success(let raw) = result, let data = raw as? [String: Any],
                      let status = data["status"] as? Int else { operation.finish(token, .failure(Failure.web)); return }
                let body = data["body"] as? String ?? ""
                do {
                    try Self.check(status, data["type"] as? String, body, action: action != nil, service: service)
                    operation.finish(token, .success(body))
                } catch { operation.finish(token, .failure(error)) }
            }
        }
    }

    enum Discovery: Error { case stale }

    static func check(_ status: Int, _ type: String?, _ body: String, action: Bool, service: Service) throws {
        if type == "opaqueredirect" || status == 401 { throw Failure.login }
        if status == 403 || body.first(where: { !$0.isWhitespace }) == "<" {
            if body.contains("cf-chl-") || body.contains("/cdn-cgi/challenge-platform") || body.contains("Just a moment") {
                throw Failure.challenge
            }
        }
        if service == .duet && status == 403 && body.contains("account_session_invalid") { throw Failure.login }
        if action && Muse.signedOut(body) { throw Failure.login }
        if action && [400,404,409].contains(status) { throw Discovery.stale }
        if status == 403 && (service == .muse || service == .gemini) { throw Failure.login }
        guard status == 200 else { throw Failure.web }
    }

    func fetch(_ path: String, body: String?, action: String?) async throws -> String {
        try await request([path], body: body, action: action)
    }

    func batch(_ paths: [String]) async throws -> String { try await request(paths, body: nil, action: nil) }
}

/// Somewhere to fetch a service's pages from, already signed in: the app's web view or the person's browser.
@MainActor protocol WebSource {
    var service: Service { get }
    func fetch(_ path: String, body: String?, action: String?) async throws -> String
    func batch(_ paths: [String]) async throws -> String
}

extension WebSource {
    func fetch(_ path: String) async throws -> String { try await fetch(path, body: nil, action: nil) }

    func usage(_ account: Int, _ action: String?) async throws -> WebResult {
        switch service {
        case .duet:
            return try await WebResult(reading: Duet.read { try await self.fetch($0) })
        case .gemini:
            var issue = Failure.login
            for index in [account] + (0...3).filter({ $0 != account }) {
                do {
                    return try WebResult(reading: Gemini.parse(await fetch(Gemini.path(index))), account: index)
                } catch Failure.login { continue }
                catch Failure.unavailable { issue = .unavailable }
            }
            throw issue
        case .muse:
            func subscription(_ id: String) async throws -> WebResult {
                let response = try await fetch("/", body: #"[{"includeAgreement":true}]"#, action: id)
                return try WebResult(reading: Muse.parse(response), action: id)
            }
            if let action {
                do { return try await subscription(action) } catch Web.Discovery.stale {}
            }
            return try await subscription(Muse.discover(self))
        case .grok:
            let response = try await fetch("/api/dashboard/get-sand-usage-status", body: "{}", action: nil)
            return try WebResult(reading: GrokBot.parse(response))
        default: throw Failure.invalid
        }
    }
}

@MainActor final class SignIn: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private let page: URL, start: URL
    private let name: String
    /// JavaScript that is true once the person is signed in. Then the tool's own page is covered while its limits are read.
    private let signedIn: String?
    private(set) var cover: NSView?
    private let check: () -> Void
    private let dismissed: () -> Void
    private let store: WKWebsiteDataStore
    private let main: WKWebView
    private var windows: [WKWebView: NSWindow] = [:]
    private var polling: Task<Void, Never>?
    private var observations: [WKWebView: NSKeyValueObservation] = [:]

    init(page: URL, start: URL, name: String = "", signedIn: String? = nil, store: WKWebsiteDataStore = .default(), check: @escaping () -> Void, dismissed: @escaping () -> Void) {
        self.page = page
        self.start = start
        self.store = store
        main = browser(store)
        self.name = name
        self.signedIn = signedIn
        self.check = check
        self.dismissed = dismissed
        super.init()
        attach(main)
        main.load(URLRequest(url: start))
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        windows[main]?.makeKeyAndOrderFront(nil)
        // A "Continue with Google" window has the same size and would be hidden behind it.
        for (view, window) in windows where view != main { window.makeKeyAndOrderFront(nil) }
    }

    private func attach(_ view: WKWebView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 720),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = view
        windows[view] = window
        view.uiDelegate = self
        view.navigationDelegate = self
        observations[view] = view.observe(\.url, options: [.initial, .new]) { [weak window] view, _ in
            MainActor.assumeIsolated { window?.title = view.url?.host ?? "Sign in" }
        }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { windows[main]?.close() }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let view = window.contentView as? WKWebView else { return }
        observations[view] = nil
        windows[view] = nil
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        if view == main {
            polling?.cancel()
            for popup in Array(windows.values) { popup.close() }
            dismissed()
        }
    }

    static func allows(_ url: URL?, subframe: Bool = false) -> Bool {
        guard !subframe, let url else { return true }
        return url.scheme == "https" || url.absoluteString.isEmpty ||
            url.absoluteString.prefix(while: { $0 != "#" }) == "about:blank"
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        Self.allows(action.request.url, subframe: action.targetFrame?.isMainFrame == false) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard Self.allows(navigationAction.request.url) else { return nil }
        let popup = browser(store, configuration)
        attach(popup)
        return popup
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard Self.failed(error) else { return }
        webView.loadHTMLString(Self.failurePage(again: start), baseURL: nil)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    /// Going to another page stops the one before it, which isn't a failure.
    static func failed(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSURLErrorDomain && error.code != NSURLErrorCancelled
    }

    static func failurePage(again: URL) -> String {
        let link = again.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        return """
        <!doctype html><meta charset="utf-8"><title>Sign in</title><style>
        :root{color-scheme:light dark}
        body{font:13px -apple-system;display:grid;place-content:center;justify-items:center;gap:8px;height:100vh;margin:0}
        h1{font-size:15px;font-weight:600;margin:0}p{margin:0 0 12px;opacity:.65}
        a{color:Canvas;background:CanvasText;text-decoration:none;font-weight:500;padding:6px 14px;border-radius:8px}
        </style><h1>The sign-in page didn’t load</h1><p>Check your internet connection</p><a href="\(link)">Try again</a>
        """
    }

    func webViewDidClose(_ webView: WKWebView) { windows[webView]?.close() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView.url?.host == page.host else { return }
        check()
        coverIfSignedIn()
        if polling == nil {
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    guard let self else { return }
                    if windows.keys.contains(where: { $0.url?.host == page.host }) { check(); coverIfSignedIn() }
                }
            }
        }
    }

    /// People sign in here to see their limits, not to use the tool.
    private func coverIfSignedIn() {
        guard let signedIn, cover == nil, main.url?.host == page.host else { return }
        main.evaluateJavaScript(signedIn, in: nil, in: .defaultClient) { [weak self] result in
            guard let self, cover == nil, windows[main] != nil, (try? result.get()) as? Bool == true else { return }
            let cover = NSHostingView(rootView: SignedInCover(name: name))
            cover.frame = main.bounds
            cover.autoresizingMask = [.width, .height]
            main.addSubview(cover)
            // Typing must not reach the page underneath.
            windows[main]?.makeFirstResponder(nil)
            self.cover = cover
        }
    }

    private func panel(_ view: WKWebView, _ message: String, confirm: Bool) async -> Bool {
        guard let window = windows[view] else { return false }
        let alert = NSAlert()
        alert.messageText = view.url?.host ?? "Sign in"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if confirm { alert.addButton(withTitle: "Cancel") }
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await panel(webView, message, confirm: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await panel(webView, message, confirm: true)
    }
}

/// Shown over the tool's page from the moment the person is signed in until the window closes.
struct SignedInCover: View {
    let name: String
    var body: some View {
        VStack(spacing: 4) {
            Text("You’re signed in").font(Theme.title).foregroundStyle(Theme.primary)
            Text("Reading your \(name) limits. This window closes by itself").font(Theme.body).foregroundStyle(Theme.secondary)
            ProgressView().controlSize(.small).padding(.top, 16).accessibilityLabel("Reading")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.window)
        .accessibilityElement(children: .combine)
    }
}
