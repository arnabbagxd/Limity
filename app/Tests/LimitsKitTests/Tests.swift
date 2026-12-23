import SwiftUI
import Testing
@testable import LimitsKit

private let duet = #"{"maple_sundial":{"started":true,"limit_dollars":20,"remaining_dollars":8}}"#
private let codex = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":10,"windowDurationMins":300,"resetsAt":1800000000},"secondary":{"usedPercent":99,"windowDurationMins":10080}}}}"#
private let gemini = #"{"rpcs":{"getUsageInfo":{"pools":[{"poolType":"GXU_WEEKLY","percentageUsed":0.5,"gxu":{"windowRefreshesAt":"2027-01-01T00:00:00Z"}}]}}}"#
private let muse = #"1:{"success":true,"subscription":{"usage":{"percentUsed":35,"resetsAt":1800000000}}}"#

@Test func providers() throws {
    #expect(try Duet.parse(duet).windows[0].remaining.share == 0.4)
    for body in ["{}", #"{"maple_sundial":null}"#, #"{"maple_sundial":{"started":false}}"#] {
        #expect(try Duet.parse(body).windows.isEmpty)
    }
    #expect(throws: Failure.invalid) { try Duet.parse(#"{"maple_sundial":{"started":true}}"#) }
    let rpc = try Codex.parse("{\"id\":1}\n{}\n" + codex)
    #expect(rpc.windows.map(\.remaining.share) == [0.9,0.01])
    let agy = try Antigravity.parse(#"{"command":{"data":{"groups":[{"name":"Pro","buckets":[{"window":"5h","remaining_fraction":0.8},{"window":"weekly","remaining_fraction":0.1,"reset_time":"2027-01-01T00:00:00Z"}]}]}}}"#)
    #expect(agy.windows.map(\.remaining.share) == [0.8,0.1])
    #expect(agy.windows[0].resetsAt == nil)
    let grok = try GrokBot.parse(#"{"usagePercent":80,"nextResetTimestampUtc":"1800000000000"}"#)
    #expect(grok.windows[0].remaining.share == 0.2)
    #expect(grok.windows[0].resetsAt == Date(timeIntervalSince1970: 1800000000))
    #expect(throws: Failure.unavailable) { try GrokBot.parse(#"{"includedLimitZero":true}"#) }
    #expect(try Muse.parse("0:garbage\n" + muse).windows[0].remaining.share == 0.65)
}

@Test func webFixtures() throws {
    for viewer in [gemini, #"{"if_can_see_usage_limits":\#(gemini)}"#] {
        let text = ")]}'\n" + #"[{"data":{"viewer":{}}},{"data":{"viewer":\#(viewer)}}]"#
        #expect(try Gemini.parse(text).windows[0].remaining.share == 0.5)
    }
    let denied = #"[{"data":{"viewer":{"if_can_see_usage_limits":null}},"errors":[{"path":["viewer","if_can_see_usage_limits"],"extensions":{"status":{"code":7}}}]}]"#
    #expect(throws: Failure.login) { try Gemini.parse(denied) }
    #expect(throws: Failure.invalid) { try Gemini.parse(denied.replacing("7", with: "5")) }
    #expect(Gemini.path(3).hasPrefix("/u/3/"))
    let chunk = "static/immutable/chunks/a.js"
    let loader = try #require(try Muse.loader("e.A(42).then(({preloadHatchSettingsData}),42,x=>{x.v(y=>Promise.all([\(chunk),\(chunk)]"))
    #expect(Muse.chunks(loader, limit: 32) == ["/_next/" + chunk])
    let id = String(repeating: "f", count: 40)
    #expect(Muse.action(#"createServerReference("\#(id)",n,"fetchSubscriptionAction")"#) == id)
}

@Test @MainActor func auth() {
    #expect(throws: Failure.login) { try Claude.parse("Not logged in") }
    #expect(throws: Failure.login) { try Codex.parse(#"{"id":2,"error":{"message":"login required"}}"#) }
    #expect(throws: Failure.login) { try Antigravity.parse(#"{"command":{"error":"login required"}}"#) }
    #expect(throws: Failure.login) { try Gemini.parse(#"[{"data":{"viewer":null}}]"#) }
    #expect(throws: Failure.login) { try Muse.parse(#"\"prelude\":{\"user\":{\"kind\":\"loggedOut\"}}"#) }
    #expect(throws: Failure.login) { try GrokBot.parse(#"{"error":"Unauthorized"}"#) }
    #expect(throws: Failure.login) { try Web.check(401, nil, "", action: false, service: .duet) }
    #expect(throws: Failure.login) { try Web.check(0, "opaqueredirect", "", action: false, service: .duet) }
    #expect(throws: Failure.challenge) { try Web.check(403, nil, "cf-chl-", action: true, service: .muse) }
    #expect(throws: Failure.web) { try Web.check(500, nil, "", action: false, service: .duet) }
    for code in [400,404,409] { #expect(throws: (any Error).self) { try Web.check(code, nil, "", action: true, service: .muse) } }
}

@Test func invalid() {
    for input in ["", "garbage", "{}"] {
        if input != "{}" { #expect(throws: Failure.invalid) { try Duet.parse(input) } }
        #expect(throws: Failure.invalid) { try Claude.parse(input) }
        #expect(throws: Failure.invalid) { try Codex.parse(input) }
        #expect(throws: Failure.invalid) { try Antigravity.parse(input) }
        #expect(throws: Failure.invalid) { try Gemini.parse(input) }
        #expect(throws: Failure.invalid) { try Muse.parse(input) }
        #expect(throws: Failure.invalid) { try GrokBot.parse(input) }
    }
    for value in ["true","null","-10","\"90\""] {
        #expect(throws: Failure.invalid) { try GrokBot.parse(#"{"usagePercent":\#(value)}"#) }
    }
    #expect(throws: Failure.invalid) { try Window("x", .fraction(.nan), nil) }
    #expect(throws: Failure.invalid) { try Window("x", .dollars(left: 0, limit: 0), nil) }
    #expect(throws: Failure.invalid) { try GrokBot.parse(#"{"usagePercent":5,"nextResetTimestampUtc":"0"}"#) }
}

@Test func dates() throws {
    let now = try Date("2026-12-31T20:00:00Z", strategy: .iso8601)
    let reading = try Claude.parse("""
    Current session: 10% used · 54m of 5h · resets Dec 31 at 11:50pm (Asia/Dubai)
    Current week (all models): 33% used · day 6 of 7 · resets Jan 1 at 1pm (Asia/Dubai)
    Current week (Fable): 5% used · resets Jan 1 at 1pm (Asia/Dubai)
    """, now: now)
    #expect(reading.windows.map(\.name) == ["5 hours","Weekly","Fable"])
    #expect(reading.windows[0].resetsAt == now - 600)
    #expect(reading.windows[0].expired(now))
    #expect(reading.windows[1].resetsAt == now + 13 * 3600)
    #expect(!reading.windows[1].expired(now))
    #expect(reading.windows[1].expired(now + 13 * 3600))
    let zone = try #require(TimeZone(identifier: "America/New_York"))
    let winter = try Date("2026-03-08T06:30:00Z", strategy: .iso8601)
    #expect(Times.reset(winter, zone: zone).contains("1:30"))
    #expect(Times.reset(winter + 3600, zone: zone).contains("3:30"))
    #expect(Times.reset(winter, zone: .gmt).contains("6:30"))
    #expect(Times.interval(26 * 3600) == "1 day 2 h")
}

@Test func commands() async throws {
    let result = try await Command.run("/bin/sh", ["-c", "head -c 5000000 /dev/zero >&2; head -c 5000000 /dev/zero"])
    #expect(result.utf8.count == 1048576)
    let rpc = try await Command.run("/bin/sh", ["-c", "read a; read b; read c; echo '{}'; echo '{\"id\":1}'; echo '\(codex)'; sleep 30"], rpc: true, timeout: .seconds(3))
    #expect(rpc == codex)
    await #expect(throws: Failure.missing) { try await Command.run("limits-no-such-tool", []) }
    await #expect(throws: Failure.command) { try await Command.run("/usr/bin/false", []) }
}

private func temporary() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

@Test func processGroup() async throws {
    let file = temporary()
    let script = "trap '' TERM; sleep 20 & echo $$ $! > \"$1\"; wait"
    await #expect(throws: Failure.timeout) {
        try await Command.run("/bin/sh", ["-c", script, "test", file.path], timeout: .milliseconds(400))
    }
    let ids = try String(contentsOf: file, encoding: .utf8).split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
    try FileManager.default.removeItem(at: file)
    #expect(ids.count == 2)
    for id in ids {
        for _ in 0..<20 where kill(id, 0) == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(kill(id, 0) == -1 && errno == ESRCH)
    }
}

@Test func cacheAndStates() throws {
    let file = temporary()
    try Data("{".utf8).write(to: file)
    #expect(Status.load(file).services.isEmpty)
    let r = try Codex.parse(codex)
    let ready = ServiceState.loading.after(.success(r))
    let old = ready.after(.failure(.timeout))
    #expect(old.reading?.observedAt == r.observedAt)
    let signedOut = old.after(.failure(.login))
    #expect(signedOut.reading?.windows.count == 2)
    #expect(signedOut.dormant)
    #expect(ServiceState.loading.after(.failure(.missing)).dormant)
    #expect(!old.dormant)
    var status = Status(services: ["Claude": old], account: 3, action: String(repeating: "a", count: 40))
    try status.save(file)
    #expect(Status.load(file).account == 3)
    #expect(Status.load(file).action == status.action)
    status.services["Claude"] = signedOut
    try status.save(file)
    #expect(Status.load(file).services["Claude"]?.reading?.windows.count == 2)
    let corrupt = try String(contentsOf: file, encoding: .utf8).replacing("0.9", with: "-1")
    try Data(corrupt.utf8).write(to: file)
    #expect(Status.load(file).services.isEmpty)
    try FileManager.default.removeItem(at: file)
}

@Test @MainActor func singleFlight() async throws {
    let file = temporary()
    var calls = [Service: Int]()
    let store = Store(file: file) { key, _, _ in
        calls[key, default: 0] += 1
        try await Task.sleep(for: .milliseconds(50))
        if key == .muse { throw Failure.login }
        if key == .codex { throw Failure.missing }
        return WebResult(reading: try Codex.parse(codex))
    }
    store.refresh(all: true)
    #expect(store.jobs.isEmpty)
    store.connectivity(true)
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<20 { group.addTask { await store.refresh(all: true) } }
    }
    for task in store.jobs.values { await task.value }
    #expect(calls.count == 7)
    #expect(calls.values.allSatisfy { $0 == 1 })
    #expect(store.state(.duet).reading != nil)
    store.refresh(opening: true)
    #expect(store.jobs.isEmpty)
    store.refresh()
    #expect(store.jobs.count == 5)
    for task in store.jobs.values { await task.value }
    #expect(Status.load(file).services.count == 7)
    try FileManager.default.removeItem(at: file)
}

private let instant = Date(timeIntervalSince1970: 1875000000)
private let offer = #"{"maple_sundial":{"started":true,"remaining_dollars":286,"limit_dollars":350,"resets_at":1875250000,"ends_at":1875900000},"cedar_ember":{"eligible":true,"grants":[{"paused":false,"resets_left":2,"ends_at":1875140000}]}}"#
private let groups = #"{"command":{"data":{"groups":[{"name":"Gemini 4 Pro","buckets":[{"window":"5h","remaining_fraction":0.81,"reset_time":1875012000},{"window":"weekly","remaining_fraction":0.47,"reset_time":1875400000}]},{"name":"Claude Opus + GPT","buckets":[{"window":"5h","remaining_fraction":0.64,"reset_time":1875012000},{"window":"weekly","remaining_fraction":0.19,"reset_time":1875400000}]}]}}}"#

private func chat(_ credits: String, _ count: Int = 0, _ details: String = "null") throws -> Reading {
    let text = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":23,"windowDurationMins":300,"resetsAt":1875009000},"secondary":{"usedPercent":62,"windowDurationMins":10080,"resetsAt":1875300000},"credits":\#(credits)},"rateLimitResetCredits":{"availableCount":\#(count),"credits":\#(details)}}}"#
    return try Codex.parse(text, now: instant)
}

private let balance = #"{"hasCredits":true,"unlimited":false,"balance":"32418.2791"}"#
private let detail = #"{"status":"available","title":"Full reset (Weekly + 5 hr)","expiresAt":1875450000}"#

@Test @MainActor func snapshots() async throws {
    let file = temporary()
    let expired = try Window("5 hours", .fraction(0.5), instant - 10)
    let weekly = try Window("Weekly", .fraction(0.16), instant + 94000)
    let reading = try Reading([expired, weekly], at: instant - 2760)
    let states: [ServiceState] = [
        .ready(reading, failure: .timeout), .needsSignIn(last: nil),
        .toolNotInstalled, .loading, .ready(try Reading([weekly], at: instant), failure: nil),
        .failed(.invalid), .notAvailable("Not in your plan")
    ]
    let entries = Dictionary(uniqueKeysWithValues: zip(Service.allCases.map(\.rawValue), states))
    try Status(services: entries).save(file)
    let mixed = Store(file: file)
    mixed.now = instant
    try FileManager.default.removeItem(at: file)
    let everyday = Store(file: file) { service, _, _ in
        switch service {
        case .duet: return try WebResult(reading: Duet.parse(offer, now: instant))
        case .codex: return try WebResult(reading: chat(balance, 1, "[\(detail)]"))
        case .antigravity: return try WebResult(reading: Antigravity.parse(groups, now: instant))
        default:
            var rows = [weekly]
            if service == .gemini {
                rows = try [Window("5 hours", .fraction(0.96), instant + 14800),
                            Window("Weekly", .fraction(0.53), instant + 375000)]
            }
            if service == .claude {
                rows.insert(try Window("5 hours", .fraction(0.72), instant + 7800), at: 0)
            }
            if service == .claude { rows.append(try Window("Sonnet", .fraction(0.91), instant + 94000)) }
            if service == .grok { rows = [try Window("Included", .fraction(0.59), instant + 260000)] }
            if service == .muse { rows = [try Window("Weekly", .fraction(0.42), instant + 480000)] }
            return try WebResult(reading: Reading(rows, at: instant))
        }
    }
    everyday.connectivity(true)
    for task in everyday.jobs.values { await task.value }
    everyday.now = instant
    #expect(everyday.bank(for: .claude)?.label == "2 banked resets")
    #expect(everyday.bank(for: .duet) == nil)
    #expect(everyday.bank(for: .codex)?.expiry == instant + 450000)
    #expect(everyday.status.services.count == 7)
    try FileManager.default.removeItem(at: file)
    let folder = URL(fileURLWithPath: ".build/snapshots")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (prefix, store, open) in [("", mixed, nil), ("everyday-", everyday, nil), ("open-", everyday, Service.claude.rawValue)] {
        for scheme in [ColorScheme.light, .dark] {
            let content = MenuView(store: store, height: 1000, login: { _ in }, open: open)
                .background(scheme == .light ? Color.white : Color(white: 0.12))
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 840)
            #expect(image.height < 1360)
            let rep = NSBitmapImageRep(cgImage: image)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent(prefix + (scheme == .light ? "light.png" : "dark.png")))
        }
    }
    everyday.connectivity(false)
}

@Test func strictFields() {
    for value in ["2026-02-31T00:00:00Z", "2026-01-01T00:00:00Zgarbage", "2026-01-01T31:00:00Z"] {
        #expect(throws: Failure.invalid) {
            try GrokBot.parse(#"{"usagePercent":5,"nextResetTimestampUtc":"\#(value)"}"#)
        }
    }
    #expect(throws: Failure.invalid) {
        try Gemini.parse(#"[{"data":{"viewer":{"rpcs":{"getUsageInfo":{"pools":"wrong"}}}}}]"#)
    }
    #expect(throws: Failure.invalid) {
        try Claude.parse("Current session: 5% used · resets Dec 32 at 3pm (UTC)")
    }
}

@Test @MainActor func resetTriggerAndOffline() async throws {
    let file = temporary()
    var calls = 0
    let store = Store(file: file) { service, _, _ in
        if service != .grok { throw Failure.invalid }
        calls += 1
        return WebResult(reading: try Reading([Window("Included", .fraction(0.75), .now + 0.2)]))
    }
    store.connectivity(true)
    for task in store.jobs.values { await task.value }
    try await Task.sleep(for: .milliseconds(2600))
    #expect(calls == 2)
    store.connectivity(false)
    try await Task.sleep(for: .milliseconds(300))
    #expect(calls == 2)
    #expect(store.state(.grok).reading != nil)
    try FileManager.default.removeItem(at: file)
}

@Test @MainActor func serviceAuthentication() {
    #expect(throws: Failure.login) { try Web.check(403, nil, "", action: false, service: .gemini) }
    #expect(throws: Failure.login) { try Web.check(403, nil, "", action: false, service: .muse) }
    #expect(throws: Failure.challenge) {
        try Web.check(200, nil, " \n<html>Just a moment</html>", action: false, service: .gemini)
    }
}

@Test @MainActor func independentServices() async throws {
    #expect(Service.claude.page == nil)
    #expect(Service.duet.page?.host == "claude.ai")
    #expect(throws: Failure.login) {
        try Web.check(403, nil, #"{"error":{"type":"account_session_invalid"}}"#, action: false, service: .duet)
    }
    let file = temporary()
    let store = Store(file: file) { service, _, _ in
        if service == .duet { throw Failure.login }
        return WebResult(reading: try Codex.parse(codex))
    }
    store.connectivity(true)
    for job in store.jobs.values { await job.value }
    #expect(store.state(.duet).dormant)
    store.connectivity(false)
    store.refresh(all: true)
    store.refresh()
    store.connectivity(true)
    #expect(store.jobs[.duet] != nil)
    for job in store.jobs.values { await job.value }
    store.connectivity(false)
    store.connectivity(true)
    #expect(store.jobs[.duet] == nil)
    #expect(store.jobs[.claude] != nil)
    for job in store.jobs.values { await job.value }
    try FileManager.default.removeItem(at: file)
}

@Test func signedOutBackoff() throws {
    for last in [nil, try Codex.parse(codex)] {
        let state = ServiceState.needsSignIn(last: last)
        for issue in [Failure.timeout, .web, .command] {
            let next = state.after(.failure(issue))
            #expect(next.dormant)
            #expect(next.reading?.observedAt == last?.observedAt)
        }
        #expect(!state.after(.failure(.unavailable)).dormant)
    }
}

@Test func overage() throws {
    #expect(try GrokBot.parse(#"{"usagePercent":101}"#).windows[0].remaining.share == 0)
    #expect(try Claude.parse("Current session: 120% used · resets Dec 17 at 1pm (UTC)").windows[0].remaining.share == 0)
    #expect(throws: Failure.invalid) { try Claude.parse("Current session: -1% used · resets Dec 17 at 1pm (UTC)") }
}

@Test func trial() throws {
    let text = #"{"includedLimitZero":true,"usagePercent":22,"sandTrialExpiresAt":"2090-01-01T00:00:00Z","nextResetTimestampUtc":"1800000000000"}"#
    let window = try GrokBot.parse(text).windows[0]
    #expect(window.resetsAt == nil)
    #expect(window.remaining.share == 0.78)
    #expect(throws: Failure.unavailable) { try GrokBot.parse(text.replacing("2090", with: "2020")) }
    #expect(try GrokBot.parse(text.replacing("true", with: "false")).windows[0].resetsAt != nil)
}

@Test func commandCancellation() async throws {
    let task = Task { try await Command.run("/bin/sleep", ["3"], timeout: .seconds(2)) }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    let start = ContinuousClock.now
    _ = try await Command.run("/bin/sh", ["-c", "echo '\(codex)'; sleep 5"], rpc: true)
    #expect(ContinuousClock.now - start < .milliseconds(900))
}

@Test func utcMidnight() throws {
    let date = try JSON(#"{"date":"2024-09-08T12:00:00Z"}"#)["date"].date()
    #expect(date == Date(timeIntervalSince1970: 1725796800))
}

@Test func failedCommandLogin() async {
    for stream in ["", " >&2"] {
        for text in ["Not logged in", "/login", #"{"command":{"error":"login required"}}"#] {
            await #expect(throws: Failure.login) {
                try await Command.run("/bin/sh", ["-c", "echo '\(text)'\(stream); exit 1"])
            }
        }
    }
    await #expect(throws: Failure.command) {
        try await Command.run("/bin/sh", ["-c", "echo broken >&2; exit 1"])
    }
}

@Test @MainActor func duetOrganizations() async throws {
    let first = UUID(), second = UUID()
    let result = try await Duet.read { path in
        if path == "/api/organizations" {
            return #"[{"uuid":"\#(first)"},{"uuid":"\#(second)"}]"#
        }
        if path.contains(first.uuidString) {
            try Web.check(403, nil, "forbidden", action: false, service: .duet)
        }
        #expect(path.contains(second.uuidString))
        return duet
    }
    #expect(result.windows[0].remaining.share == 0.4)
}

@Test func loginHints() {
    #expect(Service.claude.loginMessage == "Sign in to Claude Code in Terminal.")
    #expect(Service.codex.loginMessage == "Sign in to the ChatGPT app.")
    #expect(Service.antigravity.loginMessage == "Sign in to Antigravity.")
    #expect(Service.allCases.filter { $0.page == nil } == [.claude, .codex, .antigravity])
}

@Test @MainActor func webCallbacks() async throws {
    let op = WebOperation()
    let original = NSObject(), redirect = NSObject()
    var previous = 0
    let first: String = try await withCheckedThrowingContinuation { callback in
        previous = op.begin(callback, navigation: original)
        op.navigationEnded(original, error: URLError(.cancelled))
        op.navigationStarted(redirect)
        op.navigationEnded(original, error: URLError(.badURL))
        op.navigationEnded(redirect)
    }
    #expect(first.isEmpty)
    let second: String = try await withCheckedThrowingContinuation { callback in
        let id = op.begin(callback)
        op.navigationStarted(original)
        op.navigationEnded(original)
        op.navigationEnded(redirect, error: URLError(.badURL))
        op.finish(previous, .success("late"))
        op.finish(id, .success("current"))
    }
    #expect(second == "current")
    await #expect(throws: Failure.web) {
        try await withCheckedThrowingContinuation { callback in
            _ = op.begin(callback)
            op.fail(.web)
        } as String
    }
}

@Test @MainActor func popupPolicy() {
    for link in ["about:srcdoc", "data:text/html,hi", "blob:https://example.org/123", "javascript:void(0)"] {
        #expect(SignIn.allows(URL(string: link), subframe: true))
        #expect(!SignIn.allows(URL(string: link)))
    }
    #expect(SignIn.allows(URL(string: "about:blank#auth")))
    #expect(SignIn.allows(URL(string: "https://example.org")))
    #expect(SignIn.allows(nil))
    #expect(!SignIn.allows(URL(string: "mailto:test@example.org")))
}

@Test func resetFollowUp() {
    let date = Date()
    var schedule = ResetSchedule()
    #expect(schedule.next([date], now: date - 1) == date + 2)
    #expect(schedule.next([date], now: date + 1) == date + 2)
    schedule.fired(now: date + 2)
    #expect(schedule.next([date], now: date + 5) == date + 32)
    #expect(schedule.next([date], now: date + 15) == date + 32)
    schedule.fired(now: date + 32)
    #expect(schedule.next([date], now: date + 33) == nil)
    var overlap = ResetSchedule()
    #expect(overlap.next([date], now: date - 1) == date + 2)
    #expect(overlap.next([date], now: date + 1, completed: true) == date + 31)
    let other = date + 60
    #expect(schedule.next([date, other], now: other + 1) == other + 31)
    schedule.fired(now: other + 31)
    #expect(schedule.next([date, other], now: other + 32) == nil)
}

@Test @MainActor func challengeWait() async throws {
    let op = WebOperation()
    var checks = 0
    try await op.waitForChallenge { id in
        checks += 1
        op.finish(id, .success(checks == 1 ? "waiting" : "clear"))
    }
    #expect(checks == 2)
    await #expect(throws: Failure.challenge) {
        try await op.waitForChallenge(timeout: .milliseconds(50)) { _ in }
    }
    await #expect(throws: Failure.challenge) {
        try await op.waitForChallenge(timeout: .milliseconds(50)) { id in
            op.finish(id, .success("waiting"))
        }
    }
}

@Test func creditLabels() throws {
    func label(_ value: String, _ locale: String = "en_US") throws -> String? {
        let reading = try chat(value)
        #expect(reading.windows.count == 2)
        guard case .codex(let credits, _) = reading.extras else { return nil }
        return credits?.label(locale: Locale(identifier: locale))
    }
    #expect(try label(balance) == "32,418 credits left")
    #expect(try label(balance, "de_DE") == "32.418 credits left")
    #expect(try label(balance.replacing("2791", with: "9100")) == "32,419 credits left")
    #expect(try label(#"{"unlimited":true,"hasCredits":false,"balance":null}"#) == "Unlimited credits")
    #expect(try label(balance.replacing("true", with: "false")) == nil)
    for value in ["null", "-1", "true", "\"-5\"", "\"2x\"", "\"NaN\""] {
        #expect(try label(balance.replacing("\"32418.2791\"", with: value)) == nil)
    }
}

@Test func resetDetails() throws {
    let used = detail.replacing("available", with: "used")
    let past = detail.replacing("1875450000", with: "1875000000")
    let soon = detail.replacing("1875450000", with: "1875259200")
    let data = try chat("null", 2, "[\(used),\(past),\(detail),\(soon)]")
    let first = try #require(data.extras?.bank(at: instant))
    #expect(first.label == "2 banked resets")
    #expect(first.expiry == instant + 259200)
    #expect(first.urgent)
    #expect(data.extras?.bank(at: instant - 1)?.urgent == false)
    #expect(data.extras?.bank(at: instant + 259200)?.label == "1 banked reset · Full reset (Weekly + 5 hr)")
    #expect(data.extras?.bank(at: instant + 450000) == nil)
    #expect(try chat("null", 0, "[\(detail)]").extras == nil)
    #expect(try chat("null", 4).extras?.bank(at: instant)?.label == "4 banked resets")
    let partial = try chat("null", 3, "[\(used),\(past),\(detail)]")
    #expect(partial.extras?.bank(at: instant + 450000)?.label == "2 banked resets")
    let undated = try chat("null", 1, #"[{"status":"available","title":"Session"}]"#)
    #expect(undated.extras?.bank(at: instant)?.label == "1 banked reset · Session")
    #expect(undated.extras?.bank(at: instant)?.expiry == nil)
}

@Test func grantBoundaries() throws {
    let data = """
    {"cedar_ember":{"eligible":true,"grants":[
    {"paused":false,"resets_left":1,"starts_at":1875000000,"ends_at":1875000010},
    {"paused":false,"resets_left":2,"resets_total":3,"starts_at":1875000010},
    {"paused":true,"resets_left":3},{"paused":false,"resets_left":5,"ends_at":1875000000},
    {"paused":false,"resets_left":4,"ends_at":"bad"},{"paused":false,"resets_left":-1},
    {"paused":false,"resets_left":7,"resets_total":1},{"paused":false,"resets_left":1.2},
    {"paused":false,"resets_left":true},{"resets_left":8},null,{}]}}
    """
    let result = try Duet.parse(data, now: instant)
    #expect(result.windows.isEmpty)
    #expect(result.extras?.bank(at: instant)?.label == "1 banked reset")
    #expect(result.extras?.bank(at: instant)?.expiry == instant + 10)
    #expect(result.extras?.bank(at: instant + 10)?.label == "2 banked resets")
    #expect(result.extras?.bank(at: instant + 10)?.expiry == nil)
    let ineligible = data.replacing("\"eligible\":true", with: "\"eligible\":false")
    #expect(try Duet.parse(ineligible, now: instant).extras?.bank(at: instant) == nil)
}

@Test @MainActor func readOnlyUsage() async throws {
    let uuid = UUID().uuidString
    var paths = [String]()
    let reading = try await Duet.read(now: instant) { path in
        paths.append(path)
        if path == "/api/organizations" { return #"[{"uuid":"\#(uuid)"}]"# }
        return offer.replacing("\"paused\"", with: "\"id\":\"private-marker\",\"paused\"")
    }
    #expect(paths == ["/api/organizations", "/api/organizations/\(uuid)/usage"])
    let methods = try Codex.input.split(separator: "\n").map { try JSON(String($0))["method"].string }
    #expect(methods == ["initialize", "initialized", "account/rateLimits/read"])
    let rpc = try chat(balance, 1, "[" + detail.replacing("\"status\"", with: "\"id\":\"private-marker\",\"status\"") + "]")
    let file = temporary()
    try Status(services: [Service.duet.rawValue: .ready(reading, failure: nil),
                          Service.codex.rawValue: .ready(rpc, failure: nil)]).save(file)
    let content = try String(contentsOf: file, encoding: .utf8)
    #expect(!content.contains("private-marker"))
    let store = Store(file: file)
    store.now = instant
    #expect(store.bank(for: .claude)?.label == "2 banked resets")
    #expect(store.bank(for: .codex)?.expiry == instant + 450000)
    store.now = instant + 900000
    #expect(store.bank(for: .claude) == nil)
    #expect(store.bank(for: .codex) == nil)
    try FileManager.default.removeItem(at: file)
}

@Test @MainActor func allowanceLifecycle() throws {
    let reading = try Duet.parse(offer, now: instant)
    guard case .available(let window, let end) = Allowance(reading, now: instant) else {
        Issue.record("Missing allowance")
        return
    }
    #expect(window.figure == "$286 of $350 left")
    #expect(window.resetsAt == instant + 250000)
    #expect(end == instant + 900000)
    let zero = try Duet.parse(offer.replacing("286", with: "0"), now: instant)
    guard case .exhausted(let refill) = Allowance(zero, now: instant) else {
        Issue.record("Missing refill")
        return
    }
    #expect(refill == window.resetsAt)
    let later = instant + 900000
    for body in ["{}", offer, offer.replacing("\"started\":true", with: "\"started\":false")] {
        let inactive = try Duet.parse(body, now: body == offer ? later : instant)
        guard case .shared = Allowance(inactive, now: instant) else { Issue.record("Expected shared limits"); return }
    }
    let file = temporary()
    try Status(services: [Service.duet.rawValue: .ready(reading, failure: .timeout)]).save(file)
    let store = Store(file: file)
    store.now = later
    guard case .ready(let cached, nil) = store.menuState(.duet), case .shared = Allowance(cached, now: later)
    else { Issue.record("Expired cache must be quiet"); return }
    try FileManager.default.removeItem(at: file)
    let extended = offer.replacing("1875900000", with: "1876900000").replacing("1875250000", with: "1876250000")
    guard case .available = Allowance(try Duet.parse(extended, now: later), now: later)
    else { Issue.record("Extension ignored"); return }
    #expect(Allowance.sharedMessage == "Duet now uses your Claude limits.")
    #expect(Service.duet.loginMessage == "Sign in to see Duet credit and banked resets.")
}

@Test func tableRows() throws {
    let rows = try Antigravity.parse(groups).windows
    #expect(rows.map(\.name) == ["Gemini 5 hours", "Gemini weekly", "Claude and GPT 5 hours", "Claude and GPT weekly"])
    #expect(rows[0].figure == "81% left")
    let row = try Window("Weekly", .fraction(0.38), instant + 464400)
    #expect(row.countdown(instant) == "5 days 9 h")
    #expect(row.countdown(instant + 464400 - 3 * 3600 - 300) == "3 h 5 min")
    #expect(row.countdown(instant + 464400 - 42 * 60) == "42 min")
    #expect(row.countdown(instant + 464400 - 59) == "<1 min")
    #expect(row.countdown(instant + 464400).isEmpty)
    #expect(try Window("Weekly", .fraction(0.3), nil).countdown(instant).isEmpty)
}

@Test @MainActor func signedOutWithCache() throws {
    let file = temporary()
    let cached = try Duet.parse(offer, now: instant)
    try Status(services: [Service.duet.rawValue: .needsSignIn(last: cached)]).save(file)
    let store = Store(file: file)
    store.now = instant
    #expect(store.bank(for: .claude) == nil)
    guard case .needsSignIn(nil) = store.menuState(.duet) else {
        Issue.record("Sign in should replace the cached Duet details")
        return
    }
    try FileManager.default.removeItem(at: file)
}

@Test @MainActor func multipleOrganizations() async throws {
    let first = UUID(), second = UUID()
    let result = try await Duet.read(now: instant) { path in
        if path == "/api/organizations" { return #"[{"uuid":"\#(first)"},{"uuid":"\#(second)"}]"# }
        return path.contains(first.uuidString) ? "{}" : offer
    }
    #expect(result.windows.first?.figure == "$286 of $350 left")
    let fallback = try await Duet.read(now: instant) { path in
        if path == "/api/organizations" { return #"[{"uuid":"\#(first)"},{"uuid":"\#(second)"}]"# }
        return path.contains(first.uuidString) ? "{}" : offer.replacing("\"started\":true", with: "\"started\":false")
    }
    #expect(fallback.windows.isEmpty)
    #expect(fallback.extras?.bank(at: instant)?.label == "2 banked resets")
}

@Test func duetDailyCap() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func body(_ daily: String) -> String {
        #"{"maple_sundial":{"started":true,"remaining_dollars":300,"limit_dollars":500,"resets_at":1800300000\#(daily)}}"#
    }
    let capped = try Duet.parse(body(#","daily_remaining_dollars":56.5,"daily_limit_dollars":75,"daily_resets_at":1800050000"#), now: now)
    #expect(capped.windows.map(\.name) == ["Credit", "Daily"])
    #expect(capped.windows[1].figure == "$56.5 of $75 today")
    #expect(Line.make(.duet, capped.windows)[0].reset(after: now) == Date(timeIntervalSince1970: 1_800_300_000))
    for odd in ["", #","daily_limit_dollars":null"#, #","daily_remaining_dollars":80,"daily_limit_dollars":75"#] {
        #expect(try Duet.parse(body(odd), now: now).windows.map(\.name) == ["Credit"])
    }
}

@Test @MainActor func soonestWeeklyResetFirst() async throws {
    let now = Date()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/status.json")
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let weekly: [Service: TimeInterval] = [.claude: 5, .duet: 5, .codex: 6, .antigravity: 3, .muse: 1]
    let store = Store(file: file) { service, _, _ in
        guard service != .gemini else { throw Failure.login }
        let soon = try Window("5 hours", .fraction(1), now + 60)
        guard let days = weekly[service] else { return try WebResult(reading: Reading([soon])) }
        return try WebResult(reading: Reading([soon, Window("Weekly", .fraction(0.5), now + days * 86400)]))
    }
    store.connectivity(true)
    for job in store.jobs.values { await job.value }
    #expect(store.lines.map(\.service) == [.muse, .antigravity, .claude, .codex, .duet, .gemini, .grok])
    store.now = now + 2 * 86400
    #expect(store.lines.first?.service == .antigravity)
    #expect(store.lines.last?.service == .grok)
}

@Test func antigravityGroupOrder() throws {
    let text = #"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.4,"reset_time":"2027-01-03T00:00:00Z"},{"window":"5h","remaining_fraction":1}]},{"name":"Claude and GPT models","buckets":[{"window":"weekly","remaining_fraction":0.5,"reset_time":"2027-01-01T00:00:00Z"},{"window":"5h","remaining_fraction":1}]}]}}}"#
    #expect(try Antigravity.parse(text).windows.map(\.name) ==
        ["Claude and GPT 5 hours", "Claude and GPT weekly", "Gemini 5 hours", "Gemini weekly"])
}

@Test @MainActor func surpriseReset() async throws {
    let file = temporary()
    let start = Date()
    @MainActor final class Codex { var share = 0.1, reset = Date.now + 3 * 86400 }
    let codex = Codex()
    let store = Store(file: file) { service, _, _ in
        if service == .codex {
            return WebResult(reading: try Reading([Window("Weekly", .fraction(codex.share), codex.reset)]))
        }
        return WebResult(reading: try Reading([Window("Weekly", .fraction(0.5), start + 5 * 86400)]))
    }
    func settle() async throws { while !store.jobs.isEmpty { try await Task.sleep(for: .milliseconds(5)) } }
    store.connectivity(true)
    try await settle()
    #expect(store.lines.first?.service == .codex)
    codex.share = 1
    codex.reset = start + 7 * 86400
    store.refresh()
    try await settle()
    let window = try #require(store.state(.codex).reading?.windows.first)
    #expect(window.figure == "100% left")
    #expect(window.resetsAt == codex.reset)
    #expect(store.lines.last { $0.main != nil }?.service == .codex)
    #expect(Status.load(file).services[Service.codex.rawValue]?.reading?.windows.first?.figure == "100% left")
    store.connectivity(false)
    try FileManager.default.removeItem(at: file)
}

@Test @MainActor func sessionRenewal() async throws {
    func run(_ answers: [Failure?], renew: Bool = true) async -> (Failure?, attempts: Int, loads: Int) {
        var attempts = 0, loads = 0
        do {
            try await Web.recovering(renew: renew, pause: .zero) {
                attempts += 1
                if let issue = answers[attempts - 1] { throw issue }
            } load: { loads += 1 }
            return (nil, attempts, loads)
        } catch { return (error as? Failure, attempts, loads) }
    }
    #expect(await run([nil]) == (nil, 1, 0))
    #expect(await run([.login, nil]) == (nil, 2, 1))
    #expect(await run([.login, .login, nil]) == (nil, 3, 1))
    #expect(await run([.login, .login, .login]) == (.login, 3, 1))
    #expect(await run([.login], renew: false) == (.login, 1, 0))
    #expect(await run([.challenge, nil], renew: false) == (nil, 2, 1))
    #expect(await run([.challenge, .login, nil]) == (nil, 3, 1))
    #expect(await run([.challenge, .challenge]) == (.challenge, 2, 1))
    #expect(await run([.web]) == (.web, 1, 0))
}

@Test @MainActor func retries() async throws {
    let file = temporary()
    var calls: [Service: Int] = [:]
    let store = Store(file: file, retryDelay: .milliseconds(50)) { service, _, _ in
        calls[service, default: 0] += 1
        if service == .muse && calls[service] == 1 { throw Failure.web }
        if service == .grok { throw Failure.timeout }
        if service == .duet { throw Failure.login }
        return WebResult(reading: try Reading([Window("Weekly", .fraction(0.5), .now + 86400)]))
    }
    store.connectivity(true)
    // Wait for the retries themselves, a busy Mac can take longer than any fixed time.
    for _ in 0..<100 {
        if calls[.muse] == 2, calls[.grok] == 2, case .ready(_, nil) = store.state(.muse) { break }
        try await Task.sleep(for: .milliseconds(50))
    }
    // Long enough to notice a retry too many
    try await Task.sleep(for: .milliseconds(200))
    #expect(calls[.muse] == 2)
    guard case .ready(_, nil) = store.state(.muse) else { Issue.record("Retry should recover"); return }
    #expect(calls[.grok] == 2)
    #expect(calls[.duet] == 1)
    #expect(calls[.claude] == 1)
    store.retry(.claude)
    try await Task.sleep(for: .milliseconds(200))
    #expect(calls[.claude] == 2)
    #expect(calls[.gemini] == 1)
    store.connectivity(false)
    try FileManager.default.removeItem(at: file)
}

@Test func claudeUnstartedWindow() throws {
    let week = "Current week (all models): 0% used"
    let reading = try Claude.parse("Current session: 0% used\n\(week)", now: instant)
    #expect(reading.windows.map(\.name) == ["5 hours", "Weekly"])
    #expect(reading.windows.allSatisfy { $0.resetsAt == nil && $0.figure == "100% left" })
    #expect(throws: Failure.invalid) { try Claude.parse("\(week) · resets someday", now: instant) }
}

@Test @MainActor func weeklyLines() throws {
    let pools = Line.make(.antigravity, try Antigravity.parse(groups).windows)
    #expect(pools.map(\.pool) == ["Gemini", "Claude and GPT"])
    #expect(pools.allSatisfy { $0.main?.short == false && $0.others.map($0.label) == ["5 hours"] })
    let windows = try [Window("5 hours", .fraction(0.15), instant + 60), Window("Weekly", .fraction(0.7), instant + 600),
                       Window("Fable", .fraction(0.9), instant + 600)]
    let claude = try #require(Line.make(.claude, windows).first)
    #expect(claude.main?.name == "Weekly")
    #expect(claude.others.map(\.name) == ["5 hours", "Fable"])
    #expect(claude.warnings(instant).map(\.name) == ["5 hours"])
    #expect(claude.warnings(instant + 60).isEmpty)
    let short = try #require(Line.make(.codex, [windows[0]]).first)
    #expect(short.pool == "5 hours" && short.reset(after: instant) == nil)
    #expect(Line.make(.duet, []).first?.main == nil)
}

@Test @MainActor func poolsSortApart() throws {
    let file = temporary()
    let pools = try Reading([Window("Claude and GPT weekly", .fraction(0.4), instant + 86400),
                             Window("Gemini weekly", .fraction(0.4), instant + 3 * 86400)], at: instant)
    let claude = try Reading([Window("Weekly", .fraction(0.4), instant + 2 * 86400)], at: instant)
    try Status(services: [Service.antigravity.rawValue: .ready(pools, failure: nil),
                          Service.claude.rawValue: .ready(claude, failure: nil)]).save(file)
    let store = Store(file: file)
    store.now = instant
    #expect(store.lines.prefix(3).map(\.id) == ["AntigravityClaude and GPT", "Claude", "AntigravityGemini"])
    try FileManager.default.removeItem(at: file)
}
