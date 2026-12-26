import Foundation
import Observation

struct Status: Codable {
    private enum CodingKeys: CodingKey { case services, account, action, indexes }

    var services: [String: ServiceState] = [:]
    var account = 0
    var action: String?
    /// The same as `account`, for the accounts after the first
    var indexes: [String: Int]?

    /// Which of the Google accounts in one sign-in was read last
    func index(_ account: Account) -> Int { account.first ? self.account : indexes?[account.rawValue] ?? 0 }
    mutating func setIndex(_ index: Int, _ account: Account) {
        if account.first { self.account = index } else { indexes = (indexes ?? [:]).merging([account.rawValue: index]) { $1 } }
    }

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
        indexes = (try? box.decodeIfPresent([String: Int].self, forKey: .indexes))?.filter { (0...3).contains($0.value) }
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
    private(set) var jobs: [Account: Task<Void, Never>] = [:]
    private var signIns: [Account: SignIn] = [:]
    private var probes = Set<Account>()
    private var lastAttempt: [Account: Date] = [:]
    private var pendingRecheck = false
    private var schedules: [Account: ResetSchedule] = [:]
    private var resetTimer: Task<Void, Never>?
    private let file: URL
    private let reader: @MainActor (Account, Status, Bool) async throws -> WebResult
    private let retryDelay: Duration
    private var retrying = Set<Account>()
    private(set) var online = false
    /// Accounts the person connected. Nothing else is checked unless they ask for it.
    @ObservationIgnored var included: (Account) -> Bool = { $0.first }
    /// Sample data: no command, web view or network, whatever is clicked
    @ObservationIgnored var locked = false
    @ObservationIgnored var onResult: ((Account, Result<Reading, Failure>) -> Void)?
    /// What every "Sign in" button does
    @ObservationIgnored var onSignIn: ((Account) -> Void)?
    @ObservationIgnored private var results: [Account: Result<Reading, Failure>] = [:]
    var now = Date()
    var loginEnabled = false
    var loginError = false

    init(file: URL = Status.file,
         retryDelay: Duration = .seconds(30),
         reader: @escaping @MainActor (Account, Status, Bool) async throws -> WebResult = Store.read) {
        self.retryDelay = retryDelay
        self.file = file
        self.reader = reader
        status = Status.load(file)
    }

    func state(_ account: Account) -> ServiceState { status.services[account.rawValue] ?? .loading }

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
        for account in Account.all where included(account) {
            let age = now.timeIntervalSince(lastAttempt[account] ?? .distantPast)
            if !all && (state(account).dormant || (opening && (0..<60).contains(age))) { continue }
            start(account)
        }
    }

    func retry(_ account: Account) { start(account) }

    /// Tools that lost 5 points or more between their last two readings
    @ObservationIgnored private(set) var dropping: Set<Account> = []

    /// Checks the tools whose own pause, shorter than the usual one, is over.
    func refreshBusy(at date: Date = Date(), pause: (Account) -> TimeInterval) {
        guard !locked, online else { return }
        for account in Account.all where included(account) && !state(account).dormant {
            let pause = pause(account)
            // The timer that calls this can be a few seconds early.
            guard pause < Pace.usual, let last = lastAttempt[account], date.timeIntervalSince(last) >= pause - 10 else { continue }
            start(account)
        }
    }

    // MARK: Following the logs

    /// Tools that were just used, and whose limits can only be read by asking
    @ObservationIgnored private var used: Set<Account> = []
    /// Tools that failed a moment ago. They get no quick checks until then.
    @ObservationIgnored private var resting: [Account: Date] = [:]

    func rests(_ account: Account, at date: Date = Date()) -> Bool { resting[account].map { $0 > date } ?? false }

    /// Takes in what the logs on this Mac say, and checks a tool that was used but not in the last minute.
    func heard(_ news: LiveLogs.News, at date: Date = Date(), saving: Bool = false) {
        guard !locked, online else { return }
        if let live = news.codex, included(.codex), case .ready(let last, nil) = state(.codex) {
            switch live.fit(last, now: date) {
            case .old: break
            case .ask: used.insert(.codex)
            case .use(let reading, let changed):
                now = date
                status.services[Account.codex.rawValue] = .ready(reading, failure: nil)
                try? status.save(file)
                if changed { onResult?(.codex, .success(reading)) }
            }
        }
        if news.claude { used.insert(.claude) }
        guard !saving else { used = []; return }
        for account in used {
            guard included(account), !rests(account, at: date), case .ready(_, nil) = state(account) else { used.remove(account); continue }
            guard jobs[account] == nil, date.timeIntervalSince(lastAttempt[account] ?? .distantPast) >= Pace.used else { continue }
            start(account)
        }
    }

    /// Removes what was read from a tool, and which account it came from.
    func forget(_ account: Account) async {
        jobs[account]?.cancel()
        await jobs[account]?.value
        status.services[account.rawValue] = nil
        results[account] = nil
        if account.service == .gemini { status.setIndex(0, account) }
        if account.service == .muse { status.action = nil }
        try? status.save(file)
        scheduleReset() // the timer may still be waiting for this tool
    }

    func signingIn(_ account: Account) -> Bool { signIns[account] != nil }

    /// Tools whose sign-in window is open, but whose limits can't be read for a reason other than not being signed in
    private(set) var stuck: Set<Account> = []
    @ObservationIgnored private var misses: [Account: Int] = [:]

    /// One bad answer is normal between two sign-in pages. Several in a row are not.
    func missed(_ account: Account, _ issue: Failure) {
        let count = issue == .login || issue == .challenge ? 0 : misses[account, default: 0] + 1
        misses[account] = count
        let isStuck = count >= 3
        if stuck.contains(account) != isStuck {
            if isStuck { stuck.insert(account) } else { stuck.remove(account) }
        }
        // Muse only gets this far once signed in. Its window would stay open as a chat, so close it and say why.
        if isStuck, issue == .invalid, account.service == .muse, signIns[account] != nil {
            onResult?(account, .failure(.invalid))
            signIns[account]?.close()
        }
    }

    func closeWindow(_ account: Account) { signIns[account]?.close() }

    /// Checks one account now, even if it isn't connected yet. Nil means it couldn't be tried.
    func check(_ account: Account) async -> Result<Reading, Failure>? {
        results[account] = nil
        // A sign-in probe may already be running, and it says nothing when it fails.
        for _ in 0..<2 where results[account] == nil && !Task.isCancelled {
            start(account)
            await jobs[account]?.value
        }
        return results[account]
    }

    /// The first failure after a success is often a network still waking up, so check once more soon.
    private func retryOnce(_ account: Account, after result: Result<Reading, Failure>) {
        guard case .failure(let issue) = result, [.web, .timeout, .command].contains(issue) else {
            retrying.remove(account)
            return
        }
        guard retrying.insert(account).inserted else { return }
        Task { [weak self, retryDelay] in
            try? await Task.sleep(for: retryDelay)
            guard let self, retrying.contains(account), included(account) else { return }
            start(account)
        }
    }

    func clockChanged() {
        guard !locked else { return }
        now = Date()
        scheduleReset()
        refresh(opening: true)
    }

    private func scheduleReset(completed: Account? = nil) {
        resetTimer?.cancel()
        guard online else { return }
        let current = Date()
        var due: [Account: Date] = [:]
        for account in Account.all where included(account) && !state(account).dormant && jobs[account] == nil {
            let dates = Set(state(account).reading?.windows.compactMap(\.resetsAt) ?? [])
            due[account] = schedules[account, default: ResetSchedule()].next(dates, now: current, completed: completed == account)
        }
        guard let next = due.values.min() else { return }
        resetTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow))) } catch { return }
            guard let self, !Task.isCancelled else { return }
            now = Date()
            for (account, date) in due where date <= now && jobs[account] == nil {
                schedules[account]?.fired(now: now)
                start(account)
            }
            scheduleReset()
        }
    }

    func signIn(_ key: Account) {
        guard !locked else { return }
        if let onSignIn { onSignIn(key) } else { openWindow(key) }
    }

    /// Signs in inside the app, on the tool's own page.
    func openWindow(_ key: Account) {
        guard !locked, let page = key.page, let first = key.signInPage else { return }
        if let existing = signIns[key] { existing.show(); return }
        let window = SignIn(page: page, start: first, name: key.short, signedIn: key.service == .muse ? Muse.signedIn : nil, store: key.webStore, check: { [weak self] in self?.start(key, probe: true) },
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

    private func start(_ account: Account, probe: Bool = false) {
        guard online, !locked, jobs[account] == nil else { return }
        if probe { probes.insert(account) }
        else { lastAttempt[account] = Date() }
        used.remove(account)
        jobs[account] = Task {
            defer {
                jobs[account] = nil
                probes.remove(account)
                scheduleReset(completed: account)
            }
            var result: Result<Reading, Failure>
            var authenticated = false
            do {
                let value = try await reader(account, status, probe)
                guard !Task.isCancelled else { return }
                result = .success(value.reading)
                if let index = value.account { status.setIndex(index, account) }
                if let id = value.action { status.action = id }
                authenticated = true
            } catch {
                let issue = error as? Failure ?? .web
                authenticated = issue == .unavailable
                if probe && !authenticated { if !Task.isCancelled { missed(account, issue) }; return }
                result = .failure(issue)
            }
            guard !Task.isCancelled else { return }
            now = Date()
            if case .success(let reading) = result, let old = state(account).reading, Pace.dropped(from: old, to: reading) { dropping.insert(account) }
            else { dropping.remove(account) }
            if case .failure = result { resting[account] = now + Pace.rest }
            status.services[account.rawValue] = state(account).after(result)
            if !probe { retryOnce(account, after: result) }
            try? status.save(file)
            results[account] = result
            onResult?(account, result)
            if authenticated { signIns[account]?.close() }
        }
    }

    private static func read(_ account: Account, _ status: Status, _ probe: Bool) async throws -> WebResult {
        if account.first, BrowserLink.shared.uses(account.service) {
            return try await BrowserWeb(service: account.service, link: .shared).usage(status.account, status.action)
        }
        if let page = account.page {
            return try await Web(account.service, page: page, store: account.webStore).read(account: status.index(account), action: status.action, renew: !probe)
        }
        do {
            if account == .claude {
                return try WebResult(reading: await Claude.read { try await Command.run("claude", $0) })
            }
            if account == .codex {
                return try WebResult(reading: Codex.parse(await Command.run("codex", ["app-server"], rpc: true)))
            }
            if account == .copilot {
                return try WebResult(reading: Copilot.parse(await Command.run("gh", Copilot.arguments)))
            }
            return try WebResult(reading: Antigravity.parse(await Command.run("agy", ["usage", "--json"])))
        } catch { throw error as? Failure ?? .command }
    }
}
