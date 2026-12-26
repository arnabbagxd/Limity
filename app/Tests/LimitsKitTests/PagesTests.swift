import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@MainActor private final class Fake {
    var results: [Account: Result<Reading, Failure>] = [:]
    var installed: Set<String> = ["claude", "codex"]
    let shell: ShellModel
    private let file = FileManager.default.temporaryDirectory.appending(path: "pages-\(UUID().uuidString)")

    /// A live app whose checks and sign-ins are made up. The browser never answers.
    init(_ results: [Account: Result<Reading, Failure>] = [:],
         login: @escaping @MainActor () async throws -> Void = { try await Task.sleep(for: .seconds(600)) }) throws {
        self.results = results
        weak var me: Fake?
        let connections = Connections(ForgetfulDefaults.make())
        let store = Store(file: file.appending(path: "status.json"), retryDelay: .seconds(600)) { service, _, _ in
            try WebResult(reading: (me?.results[service] ?? .failure(.login)).get())
        }
        store.included = { connections.contains($0) }
        store.connectivity(true)
        let dashboard = Dashboard(store: store, prefs: Prefs(ForgetfulDefaults.make()), history: History(file: file.appending(path: "history.json")))
        let connector = Connector(store: store, connections: connections, login: { _ in try await login() },
                                  installed: { me?.installed.contains($0) == true }, window: { _ in })
        shell = ShellModel(dashboard, connections: connections, connector: connector)
        me = self
    }

    static func week(_ share: Double) throws -> Result<Reading, Failure> {
        .success(try Reading([LimitsKit.Window("Weekly", .fraction(share), Date() + 90_000)]))
    }

    func connect(_ services: Account...) async {
        for service in services { shell.connector.connect(service) }
        for service in services { await shell.connector.wait(service) }
    }

    func browser(_ service: Account) async throws {
        shell.connector.connect(service)
        for _ in 0..<300 where shell.connector.phase(service) != .browser { try await Task.sleep(for: .milliseconds(10)) }
        #expect(shell.connector.phase(service) == .browser)
    }

    func status(_ service: Account) -> ConnectStatus { ConnectStatus(service, shell) }

    func end() {
        for service in Account.all.filter(\.first) { shell.connector.cancel(service) }
        shell.dashboard.store.connectivity(false)
        try? FileManager.default.removeItem(at: file)
    }
}

@MainActor private func perplexity() -> HandTool {
    HandTool(id: "p", name: "Perplexity", library: "perplexity", period: .week, left: 0.8, setAt: Date(), resetsAt: Date() + 90_000, usagePage: nil)
}

/// An offscreen window, so controls and scrolling are real.
@MainActor private func host(_ view: some View, _ size: NSSize, dark: Bool = true) async throws -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size), styleMask: [.titled, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.titlebarAppearsTransparent = true
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let hosting = NSHostingView(rootView: view)
    hosting.sizingOptions = []
    hosting.safeAreaRegions = []
    window.contentView = hosting
    window.setContentSize(size)
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(150))
    return window
}

@MainActor private func scroller(_ view: NSView?) -> NSScrollView? {
    guard let view else { return nil }
    return view as? NSScrollView ?? view.subviews.lazy.compactMap { scroller($0) }.first
}

@Suite(.serialized) @MainActor struct PagesTests {
    @Test func connectRows() async throws {
        let fake = try Fake([.claude: Fake.week(0.14), .codex: Fake.week(0), .antigravity: .failure(.web)])
        defer { fake.end() }
        let shell = fake.shell, prefs = shell.dashboard.prefs
        shell.connector.lookForTools()
        #expect(fake.status(.claude) == .init(caption: "Opens in your browser", button: .connect("Sign in")))
        #expect(fake.status(.antigravity) == .init(caption: "Not installed on this Mac", button: .get))
        fake.installed = ["codex"]
        shell.connector.lookForTools()
        #expect(fake.status(.claude) == .init(caption: "Needs Claude Code on this Mac", button: .get))
        fake.installed = ["claude", "codex", "agy"]
        shell.connector.lookForTools()
        await fake.connect(.claude, .codex, .antigravity)
        #expect(fake.status(.claude) == .init(caption: "Connected, 14% left", switches: true))
        #expect(fake.status(.codex) == .init(caption: "Connected, used up", switches: true))
        #expect(fake.status(.antigravity) == .init(caption: "We couldn’t reach the service", button: .connect("Try again"), warns: true))

        prefs.hidden = [Service.claude.rawValue]
        #expect(fake.status(.claude) == .init(caption: "Hidden, not in your list or average", switches: true))
        prefs.hidden = []

        // A connected tool that later signs out offers sign-in again, and stays switchable
        fake.results[.codex] = .failure(.login)
        _ = await shell.dashboard.store.check(.codex)
        #expect(fake.status(.codex) == .init(caption: "Signed out", button: .connect("Sign in"), switches: true))
        fake.results[.claude] = .failure(.timeout)
        _ = await shell.dashboard.store.check(.claude)
        #expect(fake.status(.claude).caption.hasPrefix("Connected, 14% left, last read ") && fake.status(.claude).button == nil)
    }

    @Test func copilotRow() async throws {
        let fake = try Fake([.copilot: .success(try Reading([LimitsKit.Window("Monthly", .fraction(0.64), Date() + 900_000)]))])
        defer { fake.end() }
        fake.shell.connector.lookForTools()
        #expect(fake.status(.copilot) == .init(caption: "Needs the GitHub command on this Mac", button: .get))
        fake.installed.insert("gh")
        fake.shell.connector.lookForTools()
        #expect(fake.status(.copilot) == .init(caption: "Uses the GitHub command on this Mac", button: .connect("Check")))
        await fake.connect(.copilot)
        #expect(fake.status(.copilot) == .init(caption: "Connected, 64% left", switches: true))
    }

    /// The tool changed its page, so the app can't read it any more.
    @Test func unreadablePage() async throws {
        let fake = try Fake([.gemini: Fake.week(0.5), .claude: .failure(.invalid), .codex: Fake.week(0.7)])
        defer { fake.end() }
        let store = fake.shell.dashboard.store
        await fake.connect(.claude)
        var status = fake.status(.claude)
        #expect(status.caption == Connector.unreadable && status.warns && status.offersHand && !status.switches)
        #expect(status.hint == "You’re signed in, but Limity can’t read Claude’s limits")

        fake.shell.connections.add(.gemini)
        fake.results[.gemini] = .failure(.invalid)
        _ = await store.check(.gemini)
        status = fake.status(.gemini)
        #expect(status.caption == Connector.unreadable && status.offersHand && status.switches && status.button == .connect("Try again"))
        #expect(status.hint == "You’re signed in, but Limity can’t read Gemini’s page")

        // An earlier reading is trusted for a day.
        await fake.connect(.codex)
        fake.results[.codex] = .failure(.invalid)
        _ = await store.check(.codex)
        #expect(!fake.status(.codex).warns && fake.status(.codex).caption.hasPrefix("Connected, 70% left, last read "))
        store.now = Date() + 86_401
        #expect(fake.status(.codex).warns == (fake.shell.dashboard.tools.contains { $0.service == .codex }))
        #expect(fake.status(.codex).caption == Connector.unreadable)
    }

    @Test func browserAndCancel() async throws {
        let fake = try Fake()
        defer { fake.end() }
        try await fake.browser(.claude)
        #expect(fake.status(.claude) == .init(caption: "Waiting for your browser", button: .cancel))
        fake.shell.connector.cancel(.claude)
        #expect(fake.status(.claude).button == .connect("Sign in") && fake.shell.connections.accounts.isEmpty)
    }

    @Test func noticesInstalledTools() async throws {
        let fake = try Fake([.antigravity: .failure(.missing)])
        defer { fake.end() }
        await fake.connect(.antigravity)
        #expect(fake.shell.connector.phase(.antigravity) == .missing)
        fake.installed.insert("agy")
        fake.shell.connector.lookForTools()
        #expect(fake.status(.antigravity).button == .connect("Check"))
        #expect(!Connector.isInstalled("limity-no-such-command") && Connector.isInstalled("ls"))
    }

    /// Return presses the page's main button, and Escape leaves the form.
    @Test func keysMoveBetweenPages() async throws {
        let fake = try Fake([.claude: Fake.week(0.5)])
        defer { fake.end() }
        let shell = fake.shell, size = NSSize(width: 800, height: 600)
        func press(_ window: NSWindow, _ key: String, _ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        }
        shell.navigator.go(.welcome)
        #expect(!shell.dashboard.prefs.toldAboutUsage)
        try press(try await host(WelcomePage(shell: shell), size), "\r", 36)
        #expect(shell.navigator.screen == .connect && shell.dashboard.prefs.toldAboutUsage)

        // No Done until something is connected
        try press(try await host(ConnectPage(shell: shell), size), "\r", 36)
        #expect(shell.navigator.screen == .connect && !shell.dashboard.prefs.welcomed)
        await fake.connect(.claude)
        try press(try await host(ConnectPage(shell: shell), size), "\r", 36)
        #expect(shell.navigator.screen == .overview && shell.dashboard.prefs.welcomed)

        // Saving or leaving an existing tool goes back to its page
        shell.dashboard.prefs.byHand = [perplexity()]
        shell.navigator.go(.addTool("p"))
        try press(try await host(AddToolPage(shell: shell, id: "p"), size), "\r", 36)
        #expect(shell.navigator.screen == .tool("p") && shell.dashboard.prefs.byHand.count == 1)
        shell.navigator.go(.addTool("p"))
        let form = try await host(AddToolPage(shell: shell, id: "p"), size)
        form.makeFirstResponder(form.contentView)
        // Asks first: not every view takes this key, and one that doesn't would stop the whole run.
        form.contentView?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil)
        form.firstResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil)
        #expect(shell.navigator.screen == .tool("p"))
    }

    /// A sign-in that failed can be tracked by hand instead.
    @Test func trackByHand() async throws {
        let fake = try Fake()
        defer { fake.end() }
        fake.installed.insert("agy")
        await fake.connect(.antigravity)
        let status = fake.status(.antigravity), shell = fake.shell
        #expect(status.caption == "Sign-in didn’t finish" && status.offersHand && status.button == .connect("Try again"))
        #expect(status.hint == "Sign in on Antigravity’s own page first, then try again")
        #expect(shell.dashboard.has(.track(.antigravity)))
        shell.navigator.go(.track(.antigravity))
        let form = try await host(AddToolPage(shell: shell, id: nil, service: .antigravity), NSSize(width: 800, height: 600))
        form.contentView?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil)
        form.firstResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil)
        #expect(shell.navigator.screen == .connect)
    }

    @Test func pagesScrollWhenShort() async throws {
        let fake = try Fake()
        defer { fake.end() }
        fake.shell.dashboard.prefs.byHand = [perplexity()]
        let pages: [AnyView] = [AnyView(WelcomePage(shell: fake.shell)), AnyView(ConnectPage(shell: fake.shell)),
                                AnyView(AddToolPage(shell: fake.shell, id: "p")), AnyView(SettingsPage(shell: fake.shell))]
        for (index, page) in pages.enumerated() {
            let view = try #require(scroller(try await host(page, NSSize(width: 550, height: 260)).contentView))
            #expect((view.documentView?.frame.height ?? 0) > view.contentSize.height, "page \(index)")
            #expect((view.documentView?.frame.width ?? 999) <= 550, "page \(index)")
        }
    }

    /// Set PAGE_SHOTS to a folder to get pictures of every state.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PAGE_SHOTS"] != nil)) func pictures() async throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PAGE_SHOTS"]!)
        let demoBoard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
        demoBoard.store.locked = true
        demoBoard.store.connectivity(true)
        demoBoard.prefs.chosen = Service.codex.rawValue
        let all = Connections(ForgetfulDefaults.make())
        for tool in demoBoard.tools { all.add(tool.account) }
        let demo = ShellModel(demoBoard, connections: all)

        let fresh = try Fake()
        let busy = try Fake([.claude: Fake.week(0.14), .codex: Fake.week(0.71), .gemini: Fake.week(0.5), .muse: .failure(.web),
                             .antigravity: .failure(.missing)])
        defer { fresh.end(); busy.end() }
        busy.installed.insert("agy")
        await busy.connect(.claude, .codex, .gemini, .muse, .antigravity)
        busy.results[.codex] = .failure(.login)
        await _ = busy.shell.dashboard.store.check(.codex)
        busy.shell.dashboard.prefs.hidden = [Service.gemini.rawValue]
        busy.shell.dashboard.prefs.byHand = [perplexity()]
        let failed = try Fake([.claude: Fake.week(0.14)], login: { throw Failure.command })
        defer { failed.end() }
        await failed.connect(.claude, .codex)
        failed.shell.dashboard.prefs.welcomed = true
        #expect(failed.status(.codex).hint == "Sign in on ChatGPT’s own page first, then try again")
        let stuck = try Fake()
        defer { stuck.end() }
        stuck.installed.insert("agy")
        await stuck.connect(.antigravity)
        stuck.shell.dashboard.prefs.welcomed = true
        let changed = try Fake([.claude: Fake.week(0.14), .codex: Fake.week(0.71),
                                .copilot: .success(try Reading([LimitsKit.Window("Monthly", .fraction(0.64), Date() + 900_000)]))])
        defer { changed.end() }
        changed.installed = ["claude", "codex", "gh"]
        await changed.connect(.claude, .codex, .copilot)
        changed.shell.connections.add(.muse)
        changed.results[.muse] = .failure(.invalid)
        _ = await changed.shell.dashboard.store.check(.muse)
        changed.shell.dashboard.prefs.welcomed = true
        let waiting = try Fake()
        defer { waiting.end() }
        try await waiting.browser(.claude)

        let done = try Fake([.codex: Fake.week(0.71)])
        defer { done.end() }
        await done.connect(.codex)
        busy.shell.dashboard.prefs.welcomed = true

        let one = ShellModel(Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())))
        one.dashboard.prefs.mode = .one
        one.dashboard.prefs.chosen = Service.codex.rawValue
        one.dashboard.prefs.catColor = .blue
        let pages: [(String, AnyView, CGFloat)] = [
            ("welcome", AnyView(WelcomePage(shell: fresh.shell)), 700),
            ("connect", AnyView(ConnectPage(shell: demo)), 700),
            ("connect-first", AnyView(ConnectPage(shell: fresh.shell)), 700),
            ("connect-waiting", AnyView(ConnectPage(shell: waiting.shell)), 700),
            ("connect-done", AnyView(ConnectPage(shell: done.shell)), 700),
            ("connect-mixed", AnyView(ConnectPage(shell: busy.shell)), 700),
            ("connect-failed", AnyView(ConnectPage(shell: failed.shell)), 700),
            ("connect-hand", AnyView(ConnectPage(shell: stuck.shell)), 700),
            ("connect-changed", AnyView(ConnectPage(shell: changed.shell)), 700),
            ("track", AnyView(AddToolPage(shell: stuck.shell, id: nil, service: .antigravity)), 600),
            ("add", AnyView(AddToolPage(shell: busy.shell, id: nil)), 600),
            ("add-search", AnyView(AddToolView(dashboard: busy.shell.dashboard, search: "su")), 600),
            ("add-edit", AnyView(AddToolPage(shell: busy.shell, id: "p")), 600),
            ("settings", AnyView(SettingsPage(shell: demo)), 1153),
            ("settings-one", AnyView(SettingsPage(shell: one)), 1193),
        ]
        for dark in [true, false] {
            for width in [800.0, 550] {
                for (name, page, height) in pages {
                    let window = try await host(page, NSSize(width: width, height: height), dark: dark)
                    let view = try #require(window.contentView)
                    let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                    view.cacheDisplay(in: view.bounds, to: image)
                    try image.representation(using: .png, properties: [:])?
                        .write(to: folder.appending(path: "\(name)-\(Int(width))-\(dark ? "dark" : "light").png"))
                }
            }
        }
    }
}

private extension ConnectStatus {
    init(caption: String, button: Button? = nil, switches: Bool = false, warns: Bool = false) {
        self = Self.sample
        self.caption = caption; self.button = button; self.switches = switches; self.warns = warns
    }
    static var sample: ConnectStatus { ConnectStatus(.claude, ShellModel(Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())))) }
}
