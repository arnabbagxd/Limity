import Foundation
import Observation

struct Status: Codable {
    private enum CodingKeys: CodingKey { case services, account, action }

    var services: [String: ServiceState] = [:]
    var account = 0
    var action: String?

    static let file = URL.applicationSupportDirectory.appending(path: appName + "/status.json")

    static func load(_ url: URL) -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), let status = try? decoder.decode(Self.self, from: data),
              (0...3).contains(status.account),
              status.action.map({ $0.wholeMatch(of: /[a-f0-9]{40,128}/) != nil }) ?? true else { return Self() }
        return status
    }

    func save(_ url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

extension Status {
    /// A service that can't be read is checked again, and the others keep their readings.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        services = try box.decode([String: Saved<ServiceState>].self, forKey: .services).compactMapValues(\.value)
        account = try box.decode(Int.self, forKey: .account)
        action = try box.decodeIfPresent(String.self, forKey: .action)
    }
}

struct ResetSchedule {
    private enum Phase { case scheduled, retry(Date), done }
    private var phases: [Date: Phase] = [:]

    mutating func next(_ dates: Set<Date>, now: Date, completed: Bool = false) -> Date? {
        phases = phases.filter { dates.contains($0.key) }
        return dates.compactMap { date -> Date? in
            switch phases[date] {
            case .done: return nil
            case .retry(let due): return due
            case .scheduled where !completed: return date + 2
            default:
                if date <= now {
                    phases[date] = .retry(now + 30)
                    return now + 30
                }
                phases[date] = .scheduled
                return date + 2
            }
        }.min()
    }

    mutating func fired(now: Date) {
        for (date, phase) in phases {
            switch phase {
            case .scheduled where date <= now: phases[date] = .retry(now + 30)
            case .retry(let due) where due <= now: phases[date] = .done
            default: break
            }
        }
    }
}

@MainActor @Observable final class Store {
    private(set) var status: Status
    private(set) var jobs: [Service: Task<Void, Never>] = [:]
    private var signIns: [Service: SignIn] = [:]
    private var probes = Set<Service>()
    private var lastAttempt: [Service: Date] = [:]
    private var pendingRecheck = false
    private var schedules: [Service: ResetSchedule] = [:]
    private var resetTimer: Task<Void, Never>?
    private let file: URL
    private let reader: @MainActor (Service, Status, Bool) async throws -> WebResult
    private let retryDelay: Duration
    private var retrying = Set<Service>()
    private(set) var online = false
    /// Services the person connected. Nothing else is checked unless they ask for it.
    @ObservationIgnored var included: (Service) -> Bool = { _ in true }
    /// Sample data: no command, web view or network, whatever is clicked
    @ObservationIgnored var locked = false
    @ObservationIgnored var onResult: ((Service, Result<Reading, Failure>) -> Void)?
    /// What every "Sign in" button does
    @ObservationIgnored var onSignIn: ((Service) -> Void)?
    @ObservationIgnored private var results: [Service: Result<Reading, Failure>] = [:]
    var now = Date()
    var loginEnabled = false
    var loginError = false

    init(file: URL = Status.file,
         retryDelay: Duration = .seconds(30),
         reader: @escaping @MainActor (Service, Status, Bool) async throws -> WebResult = Store.read) {
        self.retryDelay = retryDelay
        self.file = file
        self.reader = reader
        status = Status.load(file)
    }

    func state(_ service: Service) -> ServiceState { status.services[service.rawValue] ?? .loading }

    func connectivity(_ connected: Bool) {
        let returned = connected && !online
        online = connected
        if returned {
            refresh(all: lastAttempt.isEmpty || pendingRecheck)
            pendingRecheck = false
        } else if !connected { resetTimer?.cancel() }
    }

    /// Called when the person asks for a refresh, not for automatic ones
    @ObservationIgnored var asked: () -> Void = {}

    func refreshNow() {
        asked()
        refresh(all: true)
    }

    func refresh(all: Bool = false, opening: Bool = false) {
        guard !locked else { return }
        now = Date()
        guard online else {
            if all { pendingRecheck = true }
            return
        }
        for service in Service.allCases where included(service) {
            let age = now.timeIntervalSince(lastAttempt[service] ?? .distantPast)
            if !all && (state(service).dormant || (opening && (0..<60).contains(age))) { continue }
            start(service)
        }
    }

    func retry(_ service: Service) { start(service) }

    /// Removes what was read from a tool, and which account it came from.
    func forget(_ service: Service) async {
        jobs[service]?.cancel()
        await jobs[service]?.value
        status.services[service.rawValue] = nil
        results[service] = nil
        if service == .gemini { status.account = 0 }
        if service == .muse { status.action = nil }
        try? status.save(file)
        scheduleReset() // the timer may still be waiting for this tool
    }

    func signingIn(_ service: Service) -> Bool { signIns[service] != nil }

    /// Tools whose sign-in window is open, but whose limits can't be read for a reason other than not being signed in
    private(set) var stuck: Set<Service> = []
    @ObservationIgnored private var misses: [Service: Int] = [:]

    /// One bad answer is normal between two sign-in pages. Several in a row are not.
    func missed(_ service: Service, _ issue: Failure) {
        let count = issue == .login || issue == .challenge ? 0 : misses[service, default: 0] + 1
        misses[service] = count
        let isStuck = count >= 3
        if stuck.contains(service) != isStuck {
            if isStuck { stuck.insert(service) } else { stuck.remove(service) }
        }
        // Muse only gets this far once signed in. Its window would stay open as a chat, so close it and say why.
        if isStuck, issue == .invalid, service == .muse, signIns[service] != nil {
            onResult?(service, .failure(.invalid))
            signIns[service]?.close()
        }
    }

    func closeWindow(_ service: Service) { signIns[service]?.close() }

    /// Checks one service now, even if it isn't connected yet. Nil means it couldn't be tried.
    func check(_ service: Service) async -> Result<Reading, Failure>? {
        results[service] = nil
        // A sign-in probe may already be running, and it says nothing when it fails.
        for _ in 0..<2 where results[service] == nil && !Task.isCancelled {
            start(service)
            await jobs[service]?.value
        }
        return results[service]
    }

    /// The first failure after a success is often a network still waking up, so check once more soon.
    private func retryOnce(_ service: Service, after result: Result<Reading, Failure>) {
        guard case .failure(let issue) = result, [.web, .timeout, .command].contains(issue) else {
            retrying.remove(service)
            return
        }
        guard retrying.insert(service).inserted else { return }
        Task { [weak self, retryDelay] in
            try? await Task.sleep(for: retryDelay)
            guard let self, retrying.contains(service), included(service) else { return }
            start(service)
        }
    }

    func clockChanged() {
        guard !locked else { return }
        now = Date()
        scheduleReset()
        refresh(opening: true)
    }

    private func scheduleReset(completed: Service? = nil) {
        resetTimer?.cancel()
        guard online else { return }
        let current = Date()
        var due: [Service: Date] = [:]
        for service in Service.allCases where included(service) && !state(service).dormant && jobs[service] == nil {
            let dates = Set(state(service).reading?.windows.compactMap(\.resetsAt) ?? [])
            due[service] = schedules[service, default: ResetSchedule()].next(dates, now: current, completed: completed == service)
        }
        guard let next = due.values.min() else { return }
        resetTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow))) } catch { return }
            guard let self, !Task.isCancelled else { return }
            now = Date()
            for (service, date) in due where date <= now && jobs[service] == nil {
                schedules[service]?.fired(now: now)
                start(service)
            }
            scheduleReset()
        }
    }

    func signIn(_ key: Service) {
        guard !locked else { return }
        if let onSignIn { onSignIn(key) } else { openWindow(key) }
    }

    /// Signs in inside the app, on the tool's own page.
    func openWindow(_ key: Service) {
        guard !locked, let page = key.page, let first = key.signInPage else { return }
        if let existing = signIns[key] { existing.show(); return }
        let window = SignIn(page: page, start: first, name: key.short, signedIn: key == .muse ? Muse.signedIn : nil, check: { [weak self] in self?.start(key, probe: true) },
                            dismissed: { [weak self] in
            guard let self else { return }
            signIns[key] = nil
            misses[key] = nil
            stuck.remove(key)
            if probes.contains(key) { jobs[key]?.cancel() }
        })
        signIns[key] = window
        window.show()
    }

    private func start(_ service: Service, probe: Bool = false) {
        guard online, !locked, jobs[service] == nil else { return }
        if probe { probes.insert(service) }
        else { lastAttempt[service] = Date() }
        jobs[service] = Task {
            defer {
                jobs[service] = nil
                probes.remove(service)
                scheduleReset(completed: service)
            }
            var result: Result<Reading, Failure>
            var authenticated = false
            do {
                let value = try await reader(service, status, probe)
                guard !Task.isCancelled else { return }
                result = .success(value.reading)
                if let index = value.account { status.account = index }
                if let id = value.action { status.action = id }
                authenticated = true
            } catch {
                let issue = error as? Failure ?? .web
                authenticated = issue == .unavailable
                if probe && !authenticated { if !Task.isCancelled { missed(service, issue) }; return }
                result = .failure(issue)
            }
            guard !Task.isCancelled else { return }
            now = Date()
            status.services[service.rawValue] = state(service).after(result)
            if !probe { retryOnce(service, after: result) }
            try? status.save(file)
            results[service] = result
            onResult?(service, result)
            if authenticated { signIns[service]?.close() }
        }
    }

    private static func read(_ service: Service, _ status: Status, _ probe: Bool) async throws -> WebResult {
        if BrowserLink.shared.uses(service) {
            return try await BrowserWeb(service: service, link: .shared).usage(status.account, status.action)
        }
        if let page = service.page {
            return try await Web(service, page: page).read(account: status.account, action: status.action, renew: !probe)
        }
        do {
            if service == .claude {
                let output = try await Command.run("claude", ["-p", "/usage", "--no-session-persistence",
                                                             "--strict-mcp-config", "--setting-sources", ""])
                return try WebResult(reading: Claude.parse(output))
            }
            if service == .codex {
                return try WebResult(reading: Codex.parse(await Command.run("codex", ["app-server"], rpc: true)))
            }
            return try WebResult(reading: Antigravity.parse(await Command.run("agy", ["usage", "--json"])))
        } catch { throw error as? Failure ?? .command }
    }
}
