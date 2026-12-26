import Foundation
import Testing
@testable import LimitsKit

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let soon = now + 3600, later = now + 300_000

private func stamp(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

private func limits(_ short: Double, _ long: Double, at date: Date = now, id: String = "codex", soon: Date = soon) -> String {
    #"{"timestamp":"\#(stamp(date))","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"\#(id)","primary":{"used_percent":\#(short),"window_minutes":300,"resets_at":\#(soon.timeIntervalSince1970)},"secondary":{"used_percent":\#(long),"window_minutes":10080,"resets_at":\#(later.timeIntervalSince1970)}}}}"#
}
private func answer(_ model: String = "claude-opus-5-6") -> String {
    #"{"type":"assistant","timestamp":"\#(stamp(now))","message":{"model":"\#(model)","id":"m","usage":{"output_tokens":5}}}"#
}
private func last(_ short: Double, _ long: Double, at date: Date = now - 60) throws -> Reading {
    try Reading([Window("5 hours", .usedPercent(short), soon), Window("Weekly", .usedPercent(long), later)], at: date,
                extras: .codex(credits: .balance(5), grants: []))
}

private final class Folder {
    let root = FileManager.default.temporaryDirectory.appending(path: "LiveLogs-" + UUID().uuidString)
    var logs: LiveLogs { LiveLogs(claude: root.appending(path: "c"), codex: root.appending(path: "x")) }
    deinit { try? FileManager.default.removeItem(at: root) }

    /// Stays open, as in a running session
    func open(_ path: String, _ text: String = "") throws -> FileHandle {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        return handle
    }
}
private extension FileHandle { func add(_ text: String) throws { try write(contentsOf: Data(text.utf8)) } }

@Test func newLimitsAreFoundInAnOpenLog() async throws {
    let folder = Folder(), logs = folder.logs
    let file = try folder.open("x/sessions/2020/01/01/a.jsonl", limits(1, 1) + "\n")
    // What was there before is not news
    #expect(await logs.look([.codex], all: true) == LiveLogs.News())
    try file.add(limits(2, 1) + "\n" + limits(7, 3, at: now + 1) + "\n" + limits(99, 99, at: now + 2, id: "premium") + "\n")
    let news = await logs.look([.codex], all: false)
    #expect(news.codex?.limits.map(\.used) == [7, 3] && news.codex?.limits.map(\.name) == ["5 hours", "Weekly"])
    #expect(!news.claude)
    #expect(await logs.look([.codex], all: false) == LiveLogs.News())
    // Half a line waits for the rest
    let line = limits(8, 3, at: now + 3)
    try file.add(String(line.prefix(50)))
    #expect(await logs.look([.codex], all: false).codex == nil)
    try file.add(String(line.dropFirst(50)) + "\n")
    #expect(await logs.look([.codex], all: false).codex?.limits.first?.used == 8)
    // A great deal at once is read from the end
    try file.add(String(repeating: "x", count: Int(LiveLogs.most) + 10) + "\n" + limits(9, 3, at: now + 4) + "\n")
    #expect(await logs.look([.codex], all: false).codex?.limits.first?.used == 9)
}

@Test func newSessionsAreFound() async throws {
    let folder = Folder(), logs = folder.logs, today = Date()
    _ = await logs.look([.codex, .claude], all: true)
    let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: today)
    let path = String(format: "x/sessions/%04d/%02d/%02d/new.jsonl", day.year!, day.month!, day.day!)
    let codex = try folder.open(path, limits(4, 2) + "\n")
    #expect(await logs.look([.codex, .claude], all: false, now: today).codex != nil)
    let claude = try folder.open("c/projects/p/new.jsonl", answer() + "\n")
    #expect(await !logs.look([.codex, .claude], all: false, now: today).claude)
    #expect(await logs.look([.codex, .claude], all: true, now: today).claude)
    // A tool that isn't connected isn't read
    try codex.add(limits(5, 2) + "\n")
    try claude.add(answer() + "\n")
    #expect(await logs.look([], all: true) == LiveLogs.News())
}

@Test func onlyAnswersCountAsUsingClaude() async throws {
    let folder = Folder(), logs = folder.logs
    let file = try folder.open("c/projects/p/a.jsonl")
    _ = await logs.look([.claude], all: true)
    try file.add(#"{"type":"user","message":{"content":"hello"}}"# + "\n" + answer("<synthetic>") + "\n")
    #expect(await !logs.look([.claude], all: false).claude)
    try file.add(answer() + "\n")
    #expect(await logs.look([.claude], all: false).claude)
    #expect(await !logs.look([.claude], all: false).claude)
}

@Test func logsOnlyGoOnFromTheLastReading() throws {
    func fit(_ line: String, _ old: Reading) throws -> String {
        switch try #require(Codex.Live(Data(line.utf8))).fit(old, now: now) {
        case .use(let reading, let changed):
            #expect(reading.extras != nil && reading.observedAt == now)
            return (changed ? "new " : "same ") + reading.windows.map { "\(Int(($0.remaining.share * 100).rounded()))" }.joined(separator: " ")
        case .old: return "old"
        case .ask: return "ask"
        }
    }
    let old = try last(10, 20)
    #expect(try fit(limits(12, 20), old) == "new 88 80")
    #expect(try fit(limits(10, 20), old) == "same 90 80")
    // Written by another chat a little earlier, or before the last reading, or long ago
    #expect(try fit(limits(9, 21), old) == "old")
    #expect(try fit(limits(12, 20, at: now - 90), old) == "old")
    #expect(try fit(limits(12, 20, at: now - 900), last(10, 20, at: now - 2000)) == "old")
    // Another account, or a reset since
    #expect(try fit(limits(12, 20, soon: soon + 900), old) == "ask")
    #expect(try fit(limits(12, 20), Reading([old.windows[1]], at: now - 60)) == "ask")
    #expect(Codex.Live(Data(limits(1, 1, id: "other").utf8)) == nil)
}

@MainActor private final class Fake {
    var checks: [Account] = [], results: [Account] = [], fails = false
    let file = FileManager.default.temporaryDirectory.appending(path: "live-\(UUID().uuidString).json")
    private(set) var store: Store!

    init() {
        store = Store(file: file, retryDelay: .seconds(600)) { [unowned self] account, _, _ in
            checks.append(account)
            if fails { throw Failure.invalid }
            return try WebResult(reading: Reading([Window("5 hours", .usedPercent(10), .now + 3600), Window("Weekly", .usedPercent(20), .now + 300_000)]))
        }
        store.included = { $0 == .claude || $0 == .codex }
        store.onResult = { [unowned self] account, _ in results.append(account) }
    }
    func settle() async { for job in store.jobs.values { await job.value } }
    func end() { store.connectivity(false); try? FileManager.default.removeItem(at: file) }
}

@Test @MainActor func codexFollowsItsLogWithoutAsking() async throws {
    let fake = Fake(), store = fake.store!
    defer { fake.end() }
    store.connectivity(true)
    await fake.settle()
    let reading = try #require(store.state(.codex).reading), checks = fake.checks.count, results = fake.results.count
    func live(_ used: Double, _ after: Double, moved: Double = 0) -> LiveLogs.News {
        .init(codex: Codex.Live(date: reading.observedAt + after, limits: zip(reading.windows, [used, 20]).map {
            .init(name: $0.name, used: $1, reset: $0.resetsAt! + moved)
        }))
    }
    store.heard(live(15, 5), at: reading.observedAt + 5)
    #expect(abs(store.state(.codex).reading!.windows[0].remaining.share - 0.85) < 1e-9)
    #expect(Status.load(fake.file).services[Account.codex.rawValue]?.reading?.windows[0].remaining.share == 0.85)
    // Nothing used since: no news for alerts and history
    store.heard(live(15, 8), at: reading.observedAt + 8)
    #expect(fake.checks.count == checks && fake.results.count == results + 1 && store.jobs.isEmpty)
    // Other resets need a real check, but not within a minute of the last
    store.heard(live(16, 10, moved: 9000), at: reading.observedAt + 10)
    #expect(store.jobs.isEmpty)
    store.heard(.init(), at: reading.observedAt + 70)
    #expect(Set(store.jobs.keys) == [.codex])
    await fake.settle()
}

@Test @MainActor func claudeIsCheckedAfterUseOnceAMinute() async throws {
    let fake = Fake(), store = fake.store!, start = Date()
    defer { fake.end() }
    store.connectivity(true)
    await fake.settle()
    let used = LiveLogs.News(claude: true)
    store.heard(used, at: start + 20)
    #expect(store.jobs.isEmpty)
    // The answer from before is still remembered, unless the Mac saves power
    store.heard(.init(), at: start + 65)
    #expect(Set(store.jobs.keys) == [.claude])
    await fake.settle()
    store.heard(.init(), at: start + 200)
    store.heard(used, at: start + 200, saving: true)
    store.heard(.init(), at: start + 210)
    #expect(store.jobs.isEmpty)
    // A failure stops quick checks for a while, also after a later success
    fake.fails = true
    store.retry(.claude); await fake.settle()
    fake.fails = false
    store.retry(.claude); await fake.settle()
    store.heard(used, at: start + 300)
    #expect(store.jobs.isEmpty && store.rests(.claude, at: start + 300) && !store.rests(.claude, at: start + 1000))
    store.heard(used, at: start + 1000)
    #expect(Set(store.jobs.keys) == [.claude])
    await fake.settle()
    store.included = { _ in false }
    store.heard(used, at: start + 2000)
    #expect(store.jobs.isEmpty)
}
