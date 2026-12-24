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

/// Connects one service at a time per row: check first, sign in only if needed, then check again.
@MainActor @Observable final class Connector {
    enum Phase: Equatable { case checking, browser, window, missing, note(String) }

    private let store: Store
    private let connections: Connections
    @ObservationIgnored private let login: @MainActor (Service) async throws -> Void
    @ObservationIgnored private let window: @MainActor (Service) -> Void
    @ObservationIgnored private var tasks: [Service: Task<Void, Never>] = [:]
    @ObservationIgnored private var leaving: [Service: Task<Void, Never>] = [:]
    @ObservationIgnored private let signOut: @MainActor (Service) async -> Void
    @ObservationIgnored private let installed: (String) -> Bool
    @ObservationIgnored let browser: BrowserRoute?
    @ObservationIgnored private let pause: Duration
    private var phases: [Service: Phase] = [:]
    /// Tools whose command isn't on this Mac, as of the last look
    private(set) var notInstalled: Set<Service> = []

    init(store: Store, connections: Connections,
         login: @escaping @MainActor (Service) async throws -> Void = Connector.runLogin,
         installed: @escaping (String) -> Bool = Connector.isInstalled,
         browser: BrowserRoute? = nil, pause: Duration = .seconds(3),
         signOut: @escaping @MainActor (Service) async -> Void = { _ in }, window: (@MainActor (Service) -> Void)? = nil) {
        self.signOut = signOut
        self.window = window ?? { store.openWindow($0) }
        self.browser = browser; self.pause = pause
        self.store = store; self.connections = connections; self.login = login; self.installed = installed
    }

    /// Only looks for files, never runs anything. Sample data shows one missing tool.
    func lookForTools() {
        let missing = store.locked ? [.antigravity] : Set(Service.allCases.filter { $0.command.map { !installed($0) } ?? false })
        if notInstalled != missing { notInstalled = missing }
        for (service, phase) in phases where phase == .missing && !missing.contains(service) { phases[service] = nil }
    }

    func phase(_ service: Service) -> Phase? {
        // Closing the sign-in window is how someone cancels it.
        if phases[service] == .window, !store.signingIn(service) { return nil }
        return phases[service]
    }

    func connect(_ service: Service) {
        guard tasks[service] == nil else { return }
        if store.locked { phases[service] = .note("Not available with sample data"); return }
        phases[service] = .checking
        tasks[service] = Task {
            // Signing in again must not find the account that is being signed out.
            await leaving[service]?.value
            guard !Task.isCancelled else { return }
            let result = await run(service)
            guard !Task.isCancelled else { return }
            phases[service] = result
            tasks[service] = nil
        }
    }

    func cancel(_ service: Service) {
        tasks[service]?.cancel()
        tasks[service] = nil
        phases[service] = nil
    }

    /// The browser that signs in for the person: only one that already has the extension. Everyone else gets a window.
    var browserName: String? { browser.flatMap { $0.connected ? $0.name : nil } }

    func disconnect(_ service: Service) {
        cancel(service)
        store.closeWindow(service)
        browser?.use(service, false)
        connections.remove(service)
        guard !store.locked else { return }
        leaving[service] = Task {
            await store.forget(service)
            await signOut(service)
        }
    }

    static let unreadable = "Can’t read your limits yet"

    /// The sign-in window reports success through the store.
    func finished(_ service: Service, _ result: Result<Reading, Failure>) {
        guard phases[service] == .window else { return }
        switch result {
        case .success: connections.add(service); phases[service] = nil
        case .failure(.unavailable): phases[service] = .note("Not in your plan")
        case .failure(.invalid): phases[service] = .note(Self.unreadable)
        case .failure: break
        }
    }

    func wait(_ service: Service) async {
        await leaving[service]?.value
        await tasks[service]?.value
    }

    private func run(_ service: Service) async -> Phase? {
        if service.route == .window, let browser, browserName != nil { return await runInBrowser(service, browser) }
        if service.route == .window {
            guard store.online else { return .note("You’re offline") }
            // A connected tool that only failed to load needs another try, not another sign-in.
            let signedIn = switch store.state(service) { case .ready, .failed: true; default: false }
            if connections.contains(service), signedIn {
                let again = await store.check(service)
                guard !Task.isCancelled else { return nil }
                switch again {
                case .failure(.login), .failure(.challenge), .failure(.browser): break
                default: return accept(service, again)
                }
            }
            // Opens at once. The window checks by itself, and closes when the person is signed in, already or now.
            browser?.use(service, false) // a tool that used the extension before would keep asking it
            window(service)
            return .window
        }
        let first = await store.check(service)
        guard !Task.isCancelled else { return nil }
        guard case .failure(.login) = first else { return accept(service, first) }
        switch service.route {
        case .check, .window: return .note("Sign-in didn’t finish")
        case .browser:
            phases[service] = .browser
            do { try await login(service) }
            catch Failure.missing { return .missing }
            catch Failure.timeout { return .note("Sign-in took too long") }
            catch { return .note("Sign-in didn’t finish") }
            guard !Task.isCancelled else { return nil }
            phases[service] = .checking
            let second = await store.check(service)
            guard !Task.isCancelled else { return nil }
            if case .failure(.login) = second { return .note("Sign-in didn’t finish") }
            return accept(service, second)
        }
    }

    /// Uses the account already signed in there, and opens the tool's page only when there is none.
    private func runInBrowser(_ service: Service, _ browser: BrowserRoute) async -> Phase? {
        browser.use(service, true)
        var result = await store.check(service)
        guard !Task.isCancelled else { return nil }
        guard case .failure(let issue) = result, issue == .login || issue == .challenge, let page = service.page
        else { return accept(service, result) }
        phases[service] = .browser
        browser.open(page)
        let end = ContinuousClock.now + .seconds(600)
        while ContinuousClock.now < end {
            do { try await Task.sleep(for: pause) } catch { return nil }
            result = await store.check(service)
            guard !Task.isCancelled else { return nil }
            switch result {
            // Signing in can take several pages, and the browser may restart on the way.
            case .failure(.login), .failure(.challenge), .failure(.web), .failure(.timeout), .failure(.browser), nil: continue
            default: return accept(service, result)
            }
        }
        return .note("Sign-in took too long")
    }

    private func accept(_ service: Service, _ result: Result<Reading, Failure>?) -> Phase? {
        switch result {
        case .success: connections.add(service); return nil
        case nil: return .note("You’re offline")
        case .failure(.missing): return .missing
        case .failure(.unavailable): return .note("Not in your plan")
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
