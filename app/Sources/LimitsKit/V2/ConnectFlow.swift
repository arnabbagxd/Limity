import AppKit
import Observation

extension Service {
    enum Route: Equatable {
        /// The tool's own command, which opens the default browser itself
        case browser(tool: String, arguments: [String])
        /// The app's own web window
        case window
        /// Nothing to open, only a check
        case check
    }

    var route: Route {
        switch self {
        case .claude: .browser(tool: "claude", arguments: ["auth", "login"])
        case .codex: .browser(tool: "codex", arguments: ["login"])
        case .antigravity, .copilot: .check
        case .duet, .gemini, .muse, .grok: .window
        }
    }

    /// The command that has to be on this Mac before the app can read the tool
    var command: String? {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .antigravity: "agy"
        case .copilot: "gh"
        case .duet, .gemini, .muse, .grok: nil
        }
    }

    var routeText: String {
        switch self {
        case .claude, .codex: "Opens in your browser"
        case .antigravity: "Uses the Antigravity command on this Mac"
        case .copilot: "Uses the GitHub command on this Mac"
        case .duet, .gemini, .muse, .grok: "Opens a sign-in window"
        }
    }

    func routeText(in browser: String?) -> String {
        guard route == .window, let browser else { return routeText }
        return self == .grok ? "Uses your Cursor sign-in in \(browser)" : "Uses your \(browser) sign-in"
    }

    var download: URL? {
        switch self {
        case .claude: URL(string: "https://claude.com/claude-code")
        case .codex: URL(string: "https://chatgpt.com/download")
        case .antigravity: URL(string: "https://antigravity.google")
        case .copilot: URL(string: "https://cli.github.com")
        default: nil
        }
    }
}

extension Failure {
    /// The message as a short line, without its full stop
    var line: String { message.hasSuffix(".") ? String(message.dropLast()) : message }
}

/// The person's own browser, with the Limity extension in it.
@MainActor protocol BrowserRoute: AnyObject {
    /// Nil when the extension doesn't work in the default browser
    var name: String? { get }
    var connected: Bool { get }
    func use(_ service: Service, _ on: Bool)
    func open(_ page: URL)
}

@MainActor final class YourBrowser: BrowserRoute {
    var name: String? { Browser.standard?.name }
    var connected: Bool { BrowserLink.shared.connected }
    func use(_ service: Service, _ on: Bool) { if on { BrowserLink.shared.add(service) } else { BrowserLink.shared.remove(service) } }
    func open(_ page: URL) { NSWorkspace.shared.open(page) }
}

/// Connects one account at a time per row: check first, sign in only if needed, then check again.
@MainActor @Observable final class Connector {
    enum Phase: Equatable { case checking, browser, window, missing, note(String) }

    private let store: Store
    private let connections: Connections
    @ObservationIgnored private let login: @MainActor (Service) async throws -> Void
    @ObservationIgnored private let window: @MainActor (Account) -> Void
    @ObservationIgnored private var tasks: [Account: Task<Void, Never>] = [:]
    @ObservationIgnored private var leaving: [Account: Task<Void, Never>] = [:]
    @ObservationIgnored private let signOut: @MainActor (Account) async -> Void
    @ObservationIgnored private let installed: (String) -> Bool
    @ObservationIgnored let browser: BrowserRoute?
    @ObservationIgnored private let pause: Duration
    private var phases: [Account: Phase] = [:]
    /// Tools whose command isn't on this Mac, as of the last look
    private(set) var notInstalled: Set<Service> = []

    init(store: Store, connections: Connections,
         login: @escaping @MainActor (Service) async throws -> Void = Connector.runLogin,
         installed: @escaping (String) -> Bool = Connector.isInstalled,
         browser: BrowserRoute? = nil, pause: Duration = .seconds(3),
         signOut: @escaping @MainActor (Account) async -> Void = { _ in }, window: (@MainActor (Account) -> Void)? = nil) {
        self.signOut = signOut
        self.window = window ?? { store.openWindow($0) }
        self.browser = browser; self.pause = pause
        self.store = store; self.connections = connections; self.login = login; self.installed = installed
    }

    /// Only looks for files, never runs anything. Sample data shows one missing tool.
    func lookForTools() {
        let missing = store.locked ? [.antigravity] : Set(Service.allCases.filter { $0.command.map { !installed($0) } ?? false })
        if notInstalled != missing { notInstalled = missing }
        for (account, phase) in phases where phase == .missing && !missing.contains(account.service) { phases[account] = nil }
    }

    func phase(_ account: Account) -> Phase? {
        // Closing the sign-in window is how someone cancels it.
        if phases[account] == .window, !store.signingIn(account) { return nil }
        return phases[account]
    }

    func connect(_ account: Account) {
        guard tasks[account] == nil else { return }
        if store.locked { phases[account] = .note("Not available with sample data"); return }
        phases[account] = .checking
        tasks[account] = Task {
            // Signing in again must not find the account that is being signed out.
            await leaving[account]?.value
            guard !Task.isCancelled else { return }
            let result = await run(account)
            guard !Task.isCancelled else { return }
            phases[account] = result
            tasks[account] = nil
        }
    }

    /// Accounts of a tool to list, first to last: connected, or being connected. The first when there are none.
    func accounts(_ service: Service) -> [Account] {
        let all = Account.all.filter { $0.service == service && (connections.contains($0) || phase($0) != nil) }
        return all.isEmpty ? [Account(service)] : all
    }

    /// The account "Add another account" would add. Nil when the tool can't have more.
    func another(_ service: Service) -> Account? {
        Account.all.first { $0.service == service && !connections.contains($0) && phase($0) == nil }
    }

    func cancel(_ account: Account) {
        tasks[account]?.cancel()
        tasks[account] = nil
        phases[account] = nil
    }

    /// The browser that signs in for the person: only one that already has the extension. Everyone else gets a window.
    var browserName: String? { browser.flatMap { $0.connected ? $0.name : nil } }

    func disconnect(_ account: Account) {
        cancel(account)
        store.closeWindow(account)
        if account.first { browser?.use(account.service, false) }
        connections.remove(account)
        guard !store.locked else { return }
        leaving[account] = Task {
            await store.forget(account)
            await signOut(account)
        }
    }

    static let unreadable = "Can’t read your limits yet"

    /// The sign-in window reports success through the store.
    func finished(_ account: Account, _ result: Result<Reading, Failure>) {
        guard phases[account] == .window else { return }
        switch result {
        case .success: connections.add(account); phases[account] = nil
        case .failure(.unavailable): phases[account] = .note("Not in your plan")
        case .failure(.invalid): phases[account] = .note(Self.unreadable)
        case .failure: break
        }
    }

    func wait(_ account: Account) async {
        await leaving[account]?.value
        await tasks[account]?.value
    }

    private func run(_ account: Account) async -> Phase? {
        // The browser knows one account, so any other signs in here.
        if account.first, account.route == .window, let browser, browserName != nil { return await runInBrowser(account, browser) }
        if account.route == .window {
            guard store.online else { return .note("You’re offline") }
            // A connected tool that only failed to load needs another try, not another sign-in.
            let signedIn = switch store.state(account) { case .ready, .failed: true; default: false }
            if connections.contains(account), signedIn {
                let again = await store.check(account)
                guard !Task.isCancelled else { return nil }
                switch again {
                case .failure(.login), .failure(.challenge), .failure(.browser): break
                default: return accept(account, again)
                }
            }
            // Opens at once. The window checks by itself, and closes when the person is signed in, already or now.
            if account.first { browser?.use(account.service, false) } // a tool that used the extension before would keep asking it
            window(account)
            return .window
        }
        let first = await store.check(account)
        guard !Task.isCancelled else { return nil }
        guard case .failure(.login) = first else { return accept(account, first) }
        switch account.route {
        case .check, .window: return .note("Sign-in didn’t finish")
        case .browser:
            phases[account] = .browser
            do { try await login(account.service) }
            catch Failure.missing { return .missing }
            catch Failure.timeout { return .note("Sign-in took too long") }
            catch { return .note("Sign-in didn’t finish") }
            guard !Task.isCancelled else { return nil }
            phases[account] = .checking
            let second = await store.check(account)
            guard !Task.isCancelled else { return nil }
            if case .failure(.login) = second { return .note("Sign-in didn’t finish") }
            return accept(account, second)
        }
    }

    /// Uses the account already signed in there, and opens the tool's page only when there is none.
    private func runInBrowser(_ account: Account, _ browser: BrowserRoute) async -> Phase? {
        browser.use(account.service, true)
        var result = await store.check(account)
        guard !Task.isCancelled else { return nil }
        guard case .failure(let issue) = result, issue == .login || issue == .challenge, let page = account.page
        else { return accept(account, result) }
        phases[account] = .browser
        browser.open(page)
        let end = ContinuousClock.now + .seconds(600)
        while ContinuousClock.now < end {
            do { try await Task.sleep(for: pause) } catch { return nil }
            result = await store.check(account)
            guard !Task.isCancelled else { return nil }
            switch result {
            // Signing in can take several pages, and the browser may restart on the way.
            case .failure(.login), .failure(.challenge), .failure(.web), .failure(.timeout), .failure(.browser), nil: continue
            default: return accept(account, result)
            }
        }
        return .note("Sign-in took too long")
    }

    private func accept(_ account: Account, _ result: Result<Reading, Failure>?) -> Phase? {
        switch result {
        case .success: connections.add(account); return nil
        case nil: return .note("You’re offline")
        case .failure(.missing): return .missing
        case .failure(.unavailable): return .note("Not in your plan")
        case .failure(.invalid): return .note(Self.unreadable)
        case .failure(let issue): return .note(issue.line)
        }
    }

    /// Looks in the same places as `Command.run`.
    nonisolated static func isInstalled(_ tool: String) -> Bool {
        Command.find(tool) != nil
    }

    static func runLogin(_ service: Service) async throws {
        guard case .browser(let tool, let arguments) = service.route else { return }
        _ = try await Command.run(tool, arguments, timeout: .seconds(600))
    }
}
