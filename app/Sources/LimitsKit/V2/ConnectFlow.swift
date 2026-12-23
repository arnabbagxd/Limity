import Foundation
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
        case .antigravity: .check
        case .duet, .gemini, .muse, .grok: .window
        }
    }

    /// The command that has to be on this Mac before the app can read the tool
    var command: String? {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .antigravity: "agy"
        case .duet, .gemini, .muse, .grok: nil
        }
    }

    var routeText: String {
        switch self {
        case .claude, .codex: "Opens in your browser"
        case .antigravity: "Uses the Antigravity command on this Mac"
        case .grok: "Opens a sign-in window for Cursor"
        case .duet, .gemini, .muse: "Opens a sign-in window"
        }
    }

    var download: URL? {
        switch self {
        case .claude: URL(string: "https://claude.com/claude-code")
        case .codex: URL(string: "https://chatgpt.com/download")
        case .antigravity: URL(string: "https://antigravity.google")
        default: nil
        }
    }
}

extension Failure {
    /// The message as a short line, without its full stop
    var line: String { message.hasSuffix(".") ? String(message.dropLast()) : message }
}

/// Connects one service at a time per row: check first, sign in only if needed, then check again.
@MainActor @Observable final class Connector {
    enum Phase: Equatable { case checking, browser, window, missing, note(String) }

    private let store: Store
    private let connections: Connections
    @ObservationIgnored private let login: @MainActor (Service) async throws -> Void
    @ObservationIgnored private var tasks: [Service: Task<Void, Never>] = [:]
    @ObservationIgnored private let installed: (String) -> Bool
    private var phases: [Service: Phase] = [:]
    /// Tools whose command isn't on this Mac, as of the last look
    private(set) var notInstalled: Set<Service> = []

    init(store: Store, connections: Connections,
         login: @escaping @MainActor (Service) async throws -> Void = Connector.runLogin,
         installed: @escaping (String) -> Bool = Connector.isInstalled) {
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

    func disconnect(_ service: Service) {
        cancel(service)
        connections.remove(service)
    }

    /// The sign-in window reports success through the store.
    func finished(_ service: Service, _ result: Result<Reading, Failure>) {
        guard phases[service] == .window else { return }
        switch result {
        case .success: connections.add(service); phases[service] = nil
        case .failure(.unavailable): phases[service] = .note("Not in your plan")
        case .failure: break
        }
    }

    func wait(_ service: Service) async { await tasks[service]?.value }

    private func run(_ service: Service) async -> Phase? {
        let first = await store.check(service)
        guard !Task.isCancelled else { return nil }
        guard case .failure(let issue) = first, issue == .login || (issue == .challenge && service.route == .window)
        else { return accept(service, first) }
        switch service.route {
        case .check: return .note("Sign in to \(service.short), then try again")
        case .window:
            store.signIn(service)
            return .window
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
        let files = FileManager.default, home = files.homeDirectoryForCurrentUser.path, node = home + "/.nvm/versions/node"
        var folders = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        folders += ((try? files.contentsOfDirectory(atPath: node)) ?? []).map { "\(node)/\($0)/bin" }
        if tool == "codex" { folders.append("/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin") }
        return folders.contains { files.isExecutableFile(atPath: $0 + "/" + tool) }
    }

    static func runLogin(_ service: Service) async throws {
        guard case .browser(let tool, let arguments) = service.route else { return }
        _ = try await Command.run(tool, arguments, timeout: .seconds(600))
    }
}
