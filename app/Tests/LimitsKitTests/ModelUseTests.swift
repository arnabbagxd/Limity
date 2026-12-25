import Foundation
import Testing
@testable import LimitsKit

/// Every id, model and number here is made up.
private final class Logs {
    let root = FileManager.default.temporaryDirectory.appending(path: "ModelUse-" + UUID().uuidString)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var use: ModelUse { ModelUse(claude: root.appending(path: "c"), codex: root.appending(path: "x")) }

    deinit { try? FileManager.default.removeItem(at: root) }

    func time(_ daysAgo: Double) -> String {
        now.addingTimeInterval(-daysAgo * 86400).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
    @discardableResult func write(_ path: String, _ lines: [String], end: String = "\n", daysAgo: Double = 0) throws -> URL {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines.joined(separator: "\n") + end).utf8).write(to: url)
        try touch(url, daysAgo)
        return url
    }
    func append(_ url: URL, _ text: String, daysAgo: Double = 0) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
        try touch(url, daysAgo)
    }
    func touch(_ url: URL, _ daysAgo: Double) throws {
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-daysAgo * 86400)], ofItemAtPath: url.path)
    }

    func claude(_ id: String, _ model: String, _ tokens: Int, daysAgo: Double = 1) -> String {
        #"{"message":{"model":"\#(model)","id":"\#(id)","usage":{"input_tokens":3,"cache_read_input_tokens":900000,"output_tokens":\#(tokens)}},"type":"assistant","timestamp":"\#(time(daysAgo))"}"#
    }
    func turn(_ model: String) -> String {
        #"{"timestamp":"\#(time(1))","type":"turn_context","payload":{"model":"\#(model)"}}"#
    }
    func count(_ last: Int, total: Int, daysAgo: Double = 1) -> String {
        #"{"timestamp":"\#(time(daysAgo))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total * 9),"output_tokens":\#(total)},"last_token_usage":{"input_tokens":\#(last * 9),"output_tokens":\#(last)}}}}"#
    }
    func record(_ id: String, _ last: Int) -> String {
        #"{"timestamp":"\#(time(1))","type":"token_usage_record","payload":{"response_id":"\#(id)","usage":{"input_tokens":\#(last * 9),"output_tokens":\#(last)}}}"#
    }
}

private func expect(_ shares: [ModelShare]?, _ wanted: [(String, Double)], _ place: SourceLocation = #_sourceLocation) {
    #expect(shares?.map(\.name) == wanted.map(\.0), sourceLocation: place)
    for (share, want) in zip(shares ?? [], wanted) { #expect(abs(share.share - want.1) < 1e-9, sourceLocation: place) }
}

@Test func modelUseCountsEachClaudeAnswerOnce() async throws {
    let logs = Logs()
    try logs.write("c/projects/p/a.jsonl", [
        logs.claude("m1", "claude-opus-5-6", 10), logs.claude("m1", "claude-opus-5-6", 300), logs.claude("m1", "claude-opus-5-6", 300),
        logs.claude("m2", "claude-haiku-5-5", 50), logs.claude("m3", "<synthetic>", 999)
    ])
    try logs.write("c/projects/p/b.jsonl", [logs.claude("m1", "claude-opus-5-6", 300)])
    try logs.write("c/projects/p/a/subagents/s.jsonl", [logs.claude("m4", "claude-haiku-5-5-20260101", 50)])
    expect(try await logs.use.shares(.claude, now: logs.now), [("Opus 5.6", 0.75), ("Haiku 5.5", 0.25)])
}

@Test func modelUseLeavesOutOldEntriesAndFiles() async throws {
    let logs = Logs()
    try logs.write("c/projects/p/a.jsonl", [
        logs.claude("m1", "claude-opus-5-5", 500, daysAgo: 7.1), logs.claude("m2", "claude-opus-5-6", 5, daysAgo: 6.9)
    ])
    try logs.write("c/projects/p/old.jsonl", [logs.claude("m3", "claude-haiku-5-5", 500)], daysAgo: 8)
    let use = logs.use
    expect(try await use.shares(.claude, now: logs.now), [("Opus 5.6", 1)])
    // Entries age out even when the file hasn't changed.
    #expect(try await use.shares(.claude, now: logs.now.addingTimeInterval(0.2 * 86400)) == nil)
}

@Test func modelUseIsNilWithNothingToShow() async throws {
    let logs = Logs()
    #expect(try await logs.use.shares(.claude, now: logs.now) == nil)
    #expect(try await logs.use.shares(.codex, now: logs.now) == nil)
    #expect(try await logs.use.shares(.gemini, now: logs.now) == nil)
}

@Test func modelUseSkipsBrokenLinesAndWaitsForTheLastOne() async throws {
    let logs = Logs()
    let next = logs.claude("m2", "claude-haiku-5-5", 100)
    let url = try logs.write("c/projects/p/a.jsonl", [
        #"{"type":"assistant","message":{"usage":{"output_tokens":"#, "not json", "", #"{"type":"assistant","output_tokens":4}"#,
        logs.claude("m1", "claude-opus-5-6", 100), String(next.prefix(60))
    ], end: "", daysAgo: 1)
    let use = logs.use
    expect(try await use.shares(.claude, now: logs.now), [("Opus 5.6", 1)])
    try logs.append(url, next.dropFirst(60) + "\n")
    expect(try await use.shares(.claude, now: logs.now), [("Haiku 5.5", 0.5), ("Opus 5.6", 0.5)])
}

@Test func modelUseReadsOnlyWhatIsNew() async throws {
    let logs = Logs()
    let url = try logs.write("c/projects/p/a.jsonl", [logs.claude("m1", "claude-opus-5-6", 100)], daysAgo: 1)
    let start = logs.now.addingTimeInterval(-ModelUse.period)
    func stamp() -> LogFile.Stamp { var info = stat(); stat(url.path, &info); return .init(info) }
    var file = LogFile(.claude)
    try file.read(url.path, stamp(), since: start)
    try logs.append(url, logs.claude("m2", "claude-haiku-5-5", 300) + "\n")
    try file.read(url.path, stamp(), since: start)
    #expect(file.answers.map(\.tokens) == [100, 300])

    // A rewritten file is read again from the top, even when it's longer.
    try Data((0..<9).map { logs.claude("n\($0)", "claude-opus-5-5", 7) + "\n" }.joined().utf8).write(to: url, options: [])
    try file.read(url.path, stamp(), since: start)
    #expect(file.answers.map(\.tokens) == Array(repeating: 7, count: 9))
}

@Test func modelUseReadsLinesLongerThanOnePiece() async throws {
    let logs = Logs()
    let filler = #"{"type":"user","message":{"content":"\#(String(repeating: "z", count: LogFile.piece * 2))"}}"#
    let long = logs.claude("m1", "claude-opus-5-6", 100).dropLast() + #","extra":"\#(String(repeating: "z", count: LogFile.piece))"}"#
    try logs.write("c/projects/p/a.jsonl", [filler, String(long), filler, logs.claude("m2", "claude-haiku-5-5", 300)])
    expect(try await logs.use.shares(.claude, now: logs.now), [("Haiku 5.5", 0.75), ("Opus 5.6", 0.25)])
}

@Test func modelUseCountsCodexEventsOnceAcrossAModelChange() async throws {
    let logs = Logs()
    let url = try logs.write("x/sessions/2027/01/14/a.jsonl", [
        logs.turn("gpt-5.5-codex"), logs.count(100, total: 100), logs.count(100, total: 100), logs.count(200, total: 300),
        logs.turn("gpt-5.4"), logs.count(200, total: 300), logs.count(50, total: 350)
    ], daysAgo: 1)
    let use = logs.use
    expect(try await use.shares(.codex, now: logs.now), [("GPT-5.5 Codex", 300 / 350), ("GPT-5.4", 50 / 350)])
    // The model and the running total carry over to the next read.
    try logs.append(url, logs.count(50, total: 350) + "\n" + logs.count(250, total: 600) + "\n")
    expect(try await use.shares(.codex, now: logs.now), [("GPT-5.4", 0.5), ("GPT-5.5 Codex", 0.5)])
}

@Test func modelUsePrefersCodexRecordsAndIgnoresCopies() async throws {
    let logs = Logs()
    try logs.write("x/sessions/2027/01/14/a.jsonl", [
        logs.turn("gpt-5.5-codex"), logs.record("r1", 100), logs.count(100, total: 100),
        logs.record("r2", 200), logs.record("r3", 60), logs.count(60, total: 160)
    ])
    // A session started from another one begins with a copy of its last event.
    try logs.write("x/archived_sessions/b.jsonl", [
        logs.turn("gpt-5.4"), logs.count(60, total: 160), logs.record("r4", 40), logs.count(40, total: 200)
    ])
    expect(try await logs.use.shares(.codex, now: logs.now), [("GPT-5.5 Codex", 0.9), ("GPT-5.4", 0.1)])
}

@Test func modelUseJoinsTheRestAndKeepsUnknownNames() async throws {
    let logs = Logs()
    try logs.write("c/projects/p/a.jsonl", ["mystery_1", "claude-opus-5-6[1m]", "claude-opus-5-6", "claude-sonnet-5-6", "b", "a", "c"]
        .enumerated().map { logs.claude("m\($0)", $1, [40, 15, 15, 10, 5, 10, 5][$0]) })
    expect(try await logs.use.shares(.claude, now: logs.now),
           [("mystery_1", 0.4), ("Opus 5.6", 0.3), ("Sonnet 5.6", 0.1), ("a", 0.1), ("Other models", 0.1)])
}

@Test func modelUseStopsWhenCancelled() async throws {
    let logs = Logs()
    try logs.write("c/projects/p/a.jsonl", [logs.claude("m1", "claude-opus-5-6", 100)])
    let use = logs.use, now = logs.now
    let task = Task {
        while !Task.isCancelled { await Task.yield() }
        return try await use.shares(.claude, now: now)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    expect(try await use.shares(.claude, now: now), [("Opus 5.6", 1)])
}

@Test(arguments: [
    ("claude-opus-5-6", "Opus 5.6"), ("claude-opus-5-6-20261101", "Opus 5.6"), ("claude-opus-5-6[1m]", "Opus 5.6"),
    ("claude-fable-5-2", "Fable 5.2"), ("claude-sonnet-4-20250514", "Sonnet 4"), ("claude-3-5-haiku-20241022", "Haiku 3.5"),
    ("claude-3-opus-latest", "Opus 3"), ("us.anthropic.claude-sonnet-4-5-20250929-v1:0", "Sonnet 4.5"),
    ("claude-opus-4-1@20250805", "Opus 4.1"), ("claude-next", "claude-next"), ("my-model", "my-model"),
    ("gpt-5.5-codex", "GPT-5.5 Codex"), ("gpt-5.1-codex-max", "GPT-5.1 Codex Max"), ("gpt-5-2025-08-07", "GPT-5"),
    ("gpt-6.1-sol", "GPT-6.1 Sol"), ("codex-mini-latest", "Codex Mini"), ("gpt-oss-20b", "gpt-oss-20b"), ("o4-mini", "o4-mini")
]) func modelUseNames(id: String, name: String) { #expect(ModelUse.name(id) == name) }

@Test func modelUseFollowsTheFolderVariables() {
    #expect(ModelUse.folder("CODEX_HOME", ".codex", ["CODEX_HOME": "/made/up"]).path == "/made/up")
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    #expect(ModelUse.folder("CODEX_HOME", ".codex", ["CODEX_HOME": ""]).path == home + "/.codex")
}

private func near(_ cost: Cost?, _ dollars: Double, complete: Bool = true, _ place: SourceLocation = #_sourceLocation) {
    #expect(cost.map { abs($0.dollars - dollars) < 1e-9 } == true && cost?.complete == complete, sourceLocation: place)
}

@Test func costAddsUpEachKindOfToken() async throws {
    let logs = Logs()
    func line(_ id: String, _ model: String, _ usage: String) -> String {
        #"{"message":{"model":"\#(model)","id":"\#(id)","usage":{\#(usage)}},"type":"assistant","timestamp":"\#(logs.time(1))"}"#
    }
    let usage = #""input_tokens":1000000,"cache_read_input_tokens":10000000,"cache_creation_input_tokens":3000000,"cache_creation":{"ephemeral_5m_input_tokens":2000000,"ephemeral_1h_input_tokens":1000000},"output_tokens":100000"#
    // $4 read, $2 from the cache, $10 and $8 written to it, $2 answered
    try logs.write("c/projects/p/a.jsonl", [line("m1", "claude-opus-5-6", usage), line("m1", "claude-opus-5-6", usage)])
    near(try await logs.use.week(.claude, now: logs.now).cost, 26)
    try logs.write("c/projects/p/b.jsonl", [line("m2", "claude-opus-5-6", usage + #","speed":"fast""#)])
    near(try await logs.use.week(.claude, now: logs.now).cost, 26 * 3)
    // A model without a known price makes it a minimum, and alone it gives nothing.
    try logs.write("c/projects/p/c.jsonl", [line("m3", "claude-next-9", usage)])
    near(try await logs.use.week(.claude, now: logs.now).cost, 26 * 3, complete: false)
    let other = Logs()
    try other.write("c/projects/p/a.jsonl", [line("m3", "claude-next-9", usage)])
    #expect(try await other.use.week(.claude, now: other.now).cost == nil)
}

@Test func costOfCodexCountsTheCacheOnce() async throws {
    let logs = Logs()
    func count(_ input: Int, _ cached: Int, _ output: Int, total: Int) -> String {
        #"{"timestamp":"\#(logs.time(1))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"output_tokens":\#(total)},"last_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"cache_write_input_tokens":0,"output_tokens":\#(output)}}}}"#
    }
    // 100,000 new at $2, 100,000 from the cache at $0.10, 10,000 answered at $10. Then a long one: twice the input, 1.5 times the output.
    try logs.write("x/sessions/2027/01/14/a.jsonl", [logs.turn("gpt-6.2-sol"), count(200_000, 100_000, 10_000, total: 1), count(300_000, 200_000, 10_000, total: 2)])
    near(try await logs.use.week(.codex, now: logs.now).cost, 0.2 + 0.01 + 0.1 + (0.2 + 0.02) * 2 + 0.15)
}

@Test func costSaysOnlyWhatIsTrue() {
    #expect(Cost(dollars: 38.4).text == "About $38 in the last 7 days")
    #expect(Cost(dollars: 1234.5).text?.hasPrefix("About $1,23") == true)
    #expect(Cost(dollars: 38.9, complete: false).text == "At least $38 in the last 7 days")
    #expect(Cost(dollars: 0.4).text == "Less than $1 in the last 7 days")
    #expect(Cost(dollars: 0.4, complete: false).text == nil && Cost(dollars: 0).text == nil)
    // A long prompt to Haiku costs five times as much.
    #expect(abs(Price.of("claude-haiku-5-5")!.dollars(Tokens(input: 200_000)) - 0.1) < 1e-9)
    #expect(Price.of("claude-opus-5-6[1m]") != nil && Price.of("gpt-9") == nil)
}

/// This Mac's own logs: MODEL_LIVE=1 ./test.sh --filter costLive
@Test(.enabled(if: ProcessInfo.processInfo.environment["MODEL_LIVE"] != nil)) func costLive() async throws {
    for service in [Service.claude, .codex] { print("LIVE", service, try await ModelUse().week(service)) }
}
