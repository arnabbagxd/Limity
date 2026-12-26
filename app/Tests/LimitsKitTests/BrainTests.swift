import Foundation
import Testing
@testable import LimitsKit

private let hour = 3600.0
private let twelve = WallClock(twentyFour: false)

@Test @MainActor func demoMatchesFigma() {
    let demo = Dashboard.demo(), now = demo.now
    #expect(demo.subline == "Claude may run out Thursday morning, and Grok Bot on Friday or Saturday")
    #expect(demo.menuText == "14%")
    demo.prefs.mode = .average
    #expect(demo.menuText == "61%")
    #expect(demo.rows.map(\.name) == ["Claude", "Gemini", "Grok Bot", "Claude Duet", "ChatGPT", "Muse"])
    let text = demo.rows.map { Words.outlook($0.outlook, now: now, clock: twelve) }
    #expect(text.map(\.0) == ["May run out Thu morning", "Lasts until it resets", "May run out Fri or Sat",
                              "Lasts until it resets", "Lasts until it resets", "Lasts until it resets"])
    #expect(text.map(\.1) == ["A few hours before it resets", "About 30% to spare", "About 2 days before it resets",
                              "About 70% to spare", "About 20% to spare", "About 25% to spare"])
    #expect(demo.rows.map { $0.long.map { Words.reset($0, now: now, clock: twelve) } } ==
            ["Resets Thu 1:30 PM", "Resets Fri 6 PM", "Resets Mon 9 AM", "Resets Sat 8 AM", "Resets Sun 10:50 PM", "Resets Tue 8 AM"])
    #expect(demo.rows.map { $0.short.map { Words.reset($0, now: now, clock: twelve) } } ==
            ["Resets 12:30 PM", "Not started", nil, "Resets midnight", "Resets 2:52 PM", nil])
    guard case .runsOut(let range, _) = demo.rows[0].outlook else { Issue.record("no range"); return }
    #expect(Words.likelyEmpty(range, now: now, clock: twelve) == "Likely empty between 5 AM and noon")
}

@Test @MainActor func demoFilters() {
    let demo = Dashboard.demo()
    demo.filter = .hourly
    #expect(demo.rows.map(\.name) == ["Claude", "ChatGPT", "Gemini"])
    let text = demo.rows.map(demo.outlookText)
    #expect(text.map(\.0) == ["Lasts until it resets", "Lasts until it resets", "Ready to start"])
    #expect(text.map(\.1) == ["Weekly limit is low, 14% left", nil, "The 5 hours begin when you use it"])
    #expect(demo.subline == "Claude and ChatGPT should both last until they reset")
    demo.filter = .daily
    #expect(demo.subline == "It should last until midnight")
    #expect(demo.rows.map(\.name) == ["Claude Duet"])
    demo.filter = .weekly
}

// MARK: Helpers

/// Wednesday 23 December 2026, 10:40 AM in London
private let now = Date(timeIntervalSince1970: 1_798_022_400)
private let london = WallClock(zone: TimeZone(identifier: "Europe/London")!, twentyFour: false)

private func limit(_ name: String, _ share: Double, _ hours: Double?) -> Window {
    try! Window(name, .fraction(share), hours.map { now + $0 * hour })
}

private func tool(_ service: Service, short: Window? = nil, long: Window? = nil, state: RowState = .ok) -> ToolRow {
    var row = ToolRow(id: service.rawValue, service: service, name: service.short, short: short, long: long, state: state)
    row.outlook = Forecast.outlook(long ?? short, samples: [], state: state, now: now)
    return row
}

private func week(_ service: Service, _ share: Double, _ hours: Double? = 84, state: RowState = .ok) -> ToolRow {
    tool(service, long: limit("Weekly", share, hours), state: state)
}

private struct Said: Equatable, CustomStringConvertible {
    let title, detail: String
    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }
    var description: String { title + " | " + detail }
}
private func note(_ tools: [ToolRow], _ filter: LimitFilter = .all) -> Said? {
    Words.note(tools, filter: filter, now: now, clock: london).map { Said($0.0, $0.1) }
}

private func below(_ tools: [ToolRow], _ filter: LimitFilter = .all) -> String {
    Words.subline(tools, filter: filter, now: now, clock: london)
}

private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "limits2-brain-" + UUID().uuidString).appending(path: "history.json")
}

@MainActor private func board(_ rows: [ToolRow]) -> Dashboard {
    let file = scratch()
    let store = Store(file: file.deletingLastPathComponent().appending(path: "status.json"))
    store.now = now
    return Dashboard(store: store, prefs: .scratch(), history: History(file: file), demo: rows)
}

/// A dashboard on saved readings, as if just read. Nothing is fetched because the store starts offline.
@MainActor private func live(_ services: [Service: ServiceState], history: History? = nil) throws -> Dashboard {
    let file = scratch().deletingLastPathComponent().appending(path: "status.json")
    try Status(services: Dictionary(uniqueKeysWithValues: services.map { ($0.key.rawValue, $0.value) })).save(file)
    let store = Store(file: file)
    store.now = now
    return Dashboard(store: store, prefs: .scratch(), history: history ?? History(file: scratch()))
}

// MARK: Header

@Test func headlineFollowsTheMenuBar() {
    func said(_ tools: [ToolRow], lead: Int = 0, chosen: Bool = false) -> Said {
        let text = Words.headline(tools, lead: tools[lead], chosen: chosen, now: now, clock: london)
        return Said(text.0, text.1)
    }
    let empty = week(.claude, 0, 26.0 + 50 / 60), muse = week(.muse, 0.8), gemini = week(.gemini, 0.53)
    #expect(said([empty, muse, gemini]) == Said("Claude is used up", "It’s back Thursday at 1:30 PM. Your other 2 tools still have some left"))
    #expect(said([empty, muse]).detail == "It’s back Thursday at 1:30 PM. Muse still has some left")
    #expect(said([empty]).detail == "It’s back Thursday at 1:30 PM")
    #expect(said([week(.claude, 0, nil)]) == Said("Claude is used up", "No reset time yet"))
    // A tool that can't be read isn't said to have some left.
    #expect(said([empty, muse, gemini, tool(.grok, state: .needsSignIn)]).detail
        == "It’s back Thursday at 1:30 PM. 2 of your other 3 tools still have some left")
    let soon = week(.grok, 0, 1.0 + 50 / 60)
    #expect(said([empty, soon, muse]) == Said("Claude and Grok Bot are used up", "Grok Bot is back first, at 12:30 PM. Muse still has some left"))
    #expect(said([empty, soon]) == Said("Every tool is used up", "Grok Bot is back first, at 12:30 PM"))
    #expect(said([empty, soon, muse], chosen: true) == Said("Claude is used up", "It’s back Thursday at 1:30 PM. Muse still has some left"))

    let short = tool(.claude, short: limit("5 hours", 0.09, 1.0 + 50 / 60), long: limit("Weekly", 0.6, 84))
    #expect(said([short, muse]) == Said("Claude is lowest, with 9% left right now", "Its 5-hour limit resets at 12:30 PM"))
    let daily = tool(.duet, short: limit("Daily", 0.3, 13.0 + 20 / 60), long: limit("Weekly", 0.6, 84))
    #expect(said([daily, muse]) == Said("Claude Duet is lowest, with 30% left today", "Its daily limit resets at midnight"))
    #expect(said([tool(.copilot, long: limit("Monthly", 0.4, 200)), muse]).title.hasSuffix("is lowest, with 40% left this month"))
    #expect(said([tool(.duet, long: limit("Credit", 0.4, 200)), muse]).title == "Claude Duet is lowest, with 40% left")

    // Nothing is lowest when all are full, or when only one can be read.
    let full = [week(.claude, 1), week(.muse, 1)]
    #expect(said(full).title == "100% left on all your tools")
    #expect(said([gemini, tool(.grok, state: .needsSignIn)]).title == "53% left on Gemini")
    #expect(said([muse, gemini], chosen: true).title == "80% left on Muse")
}

// MARK: History

@Test @MainActor func historyRecordsWhenItMoves() {
    let file = scratch(), history = History(file: file)
    func add(_ share: Double, _ minutes: Double, _ state: RowState = .ok) {
        history.record([week(.claude, share, state: state)], now: now + minutes * 60)
    }
    add(0.80, 0); add(0.795, 5); add(0.79, 10); add(0.79, 39); add(0.79, 40)
    add(0.50, 41, .stale(.web, since: now)); add(0.50, 42, .needsSignIn)
    #expect(history.samples("Claude").map(\.share) == [0.80, 0.79, 0.79])
    #expect(History(file: file).samples("Claude") == history.samples("Claude"))
    #expect(history.samples("Muse").isEmpty)
    history.record([week(.muse, 0.5, -1), tool(.grok)], now: now)
    #expect(history.samples("Muse").isEmpty && history.samples("Grok Bot").isEmpty)
}

@Test @MainActor func historyToleratesBadFiles() throws {
    let file = scratch()
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    for junk in ["", "{", "[1,2]", #"{"Claude":{"samples":"no"}}"#] {
        try Data(junk.utf8).write(to: file)
        let history = History(file: file)
        #expect(history.samples("Claude").isEmpty)
        history.record([week(.claude, 0.5)], now: now)
        #expect(History(file: file).samples("Claude").count == 1)
    }
}

@Test @MainActor func historyKeepsPeriodsApart() {
    let history = History(file: scratch())
    func add(_ share: Double, at hours: Double, reset: Double) {
        history.record([week(.claude, share, reset)], now: now + hours * hour)
    }
    add(0.9, at: 0, reset: 24); add(0.3, at: 20, reset: 24)
    #expect(history.samples("Claude").map(\.share) == [0.9, 0.3])
    // A new week, even one that starts lower than the old one ended
    add(0.2, at: 30, reset: 192)
    #expect(history.samples("Claude").map(\.share) == [0.2])
    // A banked reset part way through
    add(1, at: 60, reset: 192); add(0.7, at: 70, reset: 192)
    #expect(history.samples("Claude").map(\.share) == [1, 0.7])
    #expect(history.all("Claude").count == 5)
    let past = history.current("Claude", window: limit("Weekly", 0.6, 192))
    #expect(past.began == now + 60 * hour)
    // Refilled again, before a sample was taken
    #expect(history.current("Claude", window: limit("Weekly", 1, 192)).samples.isEmpty)
    // The next week is known from the reading before it is recorded
    #expect(history.current("Claude", window: limit("Weekly", 0.6, 360)).samples.isEmpty)
}

@Test @MainActor func historyLimits() {
    let history = History(file: scratch())
    history.record([week(.claude, 0.9)], now: now - 93 * 86400)
    history.record([week(.claude, 0.8)], now: now - 91 * 86400)
    history.record([week(.claude, 0.7)], now: now)
    #expect(history.all("Claude").map(\.share) == [0.8, 0.7])
    // The clock was a year ahead once
    history.record([week(.muse, 0.9, 24 * 400)], now: now + 365 * 86400)
    history.record([week(.muse, 0.8)], now: now)
    #expect(history.all("Muse").map(\.share) == [0.8])
    // One reading without the weekly limit doesn't replace the weekly samples
    history.record([tool(.claude, short: limit("5 hours", 0.2, 2))], now: now + hour)
    #expect(history.all("Claude").map(\.share) == [0.8, 0.7])
}

// MARK: Forecast

@Test func periods() {
    let table: [(String, Double?)] = [("Weekly", 168), ("Gemini weekly", 168), ("Daily", 24), ("5 hours", 5), ("Gemini 5 hours", 5),
                                      ("1 hours", 1), ("90 min", 1.5), ("720 hours", 720), ("Credit", nil), ("Sonnet", nil), ("0 hours", nil), ("", nil)]
    for (name, hours) in table { #expect(Window.period(name) == hours.map { $0 * hour }, "\(name)") }
    #expect(limit("5 hours", 1, nil).hourly && limit("90 min", 1, nil).hourly)
    #expect(!limit("Daily", 1, nil).hourly && limit("24 hours", 1, nil).daily && !limit("720 hours", 1, nil).hourly)
}

@Test func forecastUnknown() {
    func why(_ window: Window?, _ state: RowState = .ok) -> String? {
        if case .unknown(let why) = Forecast.outlook(window, samples: [], state: state, now: now) { why } else { nil }
    }
    #expect(why(nil) != nil)
    #expect(why(limit("Weekly", 0.5, nil)) == "No reset time to go by")
    #expect(why(limit("Weekly", 1, nil)) == "Not started")
    #expect(why(limit("Credit", 0.5, 20)) != nil)
    #expect(why(limit("Weekly", 1, 84)) == "Not used yet")
    #expect(why(limit("Weekly", 0.5, 165)) == "Not enough use yet to estimate")
    #expect(why(limit("Weekly", 0.5, 160)) == nil)
    #expect(why(limit("Weekly", 0.5, 400)) == "Not enough use yet to estimate")
    #expect(why(limit("Weekly", 0.5, -1)) == "Waiting for a fresh reading")
    for state: RowState in [.stale(.web, since: now), .offline, .checking, .needsSignIn, .failed(.web)] {
        #expect(why(limit("Weekly", 0.1, 84), state) != nil)
    }
}

@Test func forecastFromOneReading() {
    #expect(Forecast.outlook(limit("Weekly", 0, 84), samples: [], state: .ok, now: now) == .usedUp(until: now + 84 * hour))
    #expect(Forecast.outlook(limit("Credit", 0, nil), samples: [], state: .ok, now: now) == .usedUp(until: nil))
    guard case .lasts(let spare) = Forecast.outlook(limit("Weekly", 0.7, 84), samples: [], state: .ok, now: now) else { Issue.record("lasts"); return }
    #expect(abs(spare - 0.4) < 1e-6)
    // 80% used in half a week: empty in about 21 hours, give or take
    guard case .runsOut(let range, let reset) = Forecast.outlook(limit("Weekly", 0.2, 84), samples: [], state: .ok, now: now) else { Issue.record("runs out"); return }
    #expect(range.contains(now + 21 * hour) && range.lowerBound > now && range.upperBound < reset)
    // A little over pace isn't worth an alarm
    #expect(Forecast.outlook(limit("Weekly", 0.48, 84), samples: [], state: .ok, now: now) == .unknown("Could go either way"))
}

@Test func forecastUsesRecentPace() {
    let window = limit("Weekly", 0.4, 84)
    func outlook(_ dayAgo: Double) -> Outlook {
        Forecast.outlook(window, samples: [Sample(at: now - 24 * hour, share: dayAgo)], state: .ok, now: now)
    }
    guard case .runsOut(let steady, _) = outlook(0.4 + 24 * 0.6 / 84), case .runsOut(let faster, _) = outlook(0.8) else { Issue.record("runs out"); return }
    #expect(faster.lowerBound < steady.lowerBound)
    // A quiet day takes the warning away
    #expect(outlook(0.4) == .unknown("Could go either way"))
    // Samples covering only minutes, from an older period, or below today's share say nothing about pace
    let plain = Forecast.outlook(window, samples: [], state: .ok, now: now)
    for sample in [Sample(at: now - 600, share: 0.9), Sample(at: now - 100 * hour, share: 0.9), Sample(at: now - 24 * hour, share: 0.1)] {
        #expect(Forecast.outlook(window, samples: [sample], state: .ok, now: now) == plain)
    }
    // Refilled a day ago, so the pace is 40% a day and not 40% in half a week
    let refill = [Sample(at: now - 24 * hour, share: 1)]
    guard case .runsOut = Forecast.outlook(limit("Weekly", 0.6, 84), samples: refill, state: .ok, now: now, began: now - 24 * hour)
    else { Issue.record("runs out"); return }
}

@Test func forecastNeverPassesTheReset() {
    for share in stride(from: 0.01, through: 0.99, by: 0.02) {
        for left in stride(from: 0.5, through: 167.5, by: 3) {
            for ago in [0.0, 0.05, 0.3] {
                let samples = ago == 0 ? [] : [Sample(at: now - 24 * hour, share: min(1, share + ago))]
                switch Forecast.outlook(limit("Weekly", share, left), samples: samples, state: .ok, now: now) {
                case .runsOut(let range, let reset): #expect(range.lowerBound >= now && range.upperBound < reset)
                case .lasts(let spare): #expect(spare > 0 && spare <= share)
                case .usedUp: Issue.record("not used up")
                case .unknown: break
                }
            }
        }
    }
}

// MARK: Times

@Test func resetTimes() {
    func text(_ hours: Double, _ clock: WallClock = london) -> String { Words.reset(limit("Weekly", 0.5, hours), now: now, clock: clock) }
    #expect(text(1.83) == "Resets 12:30 PM")
    #expect(text(2 - 40.0 / 60) == "Resets 12 PM")
    #expect(text(13 + 20.0 / 60) == "Resets midnight")
    #expect(text(37 + 20.0 / 60) == "Resets Fri 12 AM")
    #expect(text(26 + 50.0 / 60) == "Resets Thu 1:30 PM")
    #expect(text(6 * 24) == "Resets Tue 10:40 AM")
    #expect(text(7 * 24) == "Resets Wed 30 Dec, 10:40 AM")
    #expect(text(-1) == "Reset due")
    #expect(Words.reset(limit("Weekly", 0.5, nil), now: now) == "Not started")
    var clock = london
    clock.twentyFour = true
    #expect(text(26 + 50.0 / 60, clock) == "Resets Thu 13:30")
    #expect(text(-1 + 23, clock) == "Resets Thu 08:40")
    #expect(text(13 + 20.0 / 60, clock) == "Resets midnight")
}

@Test func timeZones() {
    // 13:30 in London is already Friday in Auckland and has a half hour in Kolkata
    let window = limit("Weekly", 0.5, 26 + 50.0 / 60)
    let table = [("Pacific/Auckland", "Resets Fri 2:30 AM"), ("Asia/Kolkata", "Resets Thu 7 PM"), ("America/Los_Angeles", "Resets Thu 5:30 AM")]
    for (zone, text) in table {
        #expect(Words.reset(window, now: now, clock: WallClock(zone: TimeZone(identifier: zone)!, twentyFour: false)) == text)
    }
    // Clocks go forward on Sunday 29 March 2026: still one calendar day apart, though only 23 hours
    let saturday = Date(timeIntervalSince1970: 1_774_782_000 - 86400) // Saturday 11:00
    let sunday = Date(timeIntervalSince1970: 1_774_782_000 - hour) // Sunday 11:00 summer time
    #expect(london.moment(sunday, now: saturday) == "Sun 11 AM")
}

@Test func stretches() {
    func text(_ from: Double, _ to: Double, long: Bool = false, on: Bool = false) -> String {
        // Hours counted from midnight today
        let midnight = now - (10 + 40.0 / 60) * hour
        return london.stretch(midnight + from * hour ... midnight + to * hour, now: now, long: long, on: on)
    }
    #expect(text(29, 36) == "Thu morning")
    #expect(text(29, 36, long: true) == "Thursday morning")
    #expect(text(29, 36, long: true, on: true) == "on Thursday morning")
    #expect(text(30, 40) == "Thu")
    #expect(text(30, 40, long: true) == "on Thursday")
    #expect(text(25, 28) == "early Thu")
    #expect(text(45, 47) == "Thu night")
    #expect(text(66, 91) == "Fri or Sat")
    #expect(text(66, 91, long: true) == "on Friday or Saturday")
    #expect(text(50, 110) == "Fri to Sun")
    #expect(text(50, 110, long: true) == "between Friday and Sunday")
    #expect(text(13, 16) == "this afternoon")
    #expect(text(11, 20) == "today")
    #expect(text(21, 24) == "tonight")
    #expect(text(20, 30) == "today or Thu")
    #expect(text(20, 60) == "by Fri")
}

@Test func outlookGaps() {
    func gap(_ hours: Double) -> String? {
        Words.outlook(.runsOut(now + hour ... now + 3 * hour, reset: now + (2 + hours) * hour), now: now, clock: london).1
    }
    #expect(gap(1) == "Shortly before it resets")
    #expect(gap(5) == "A few hours before it resets")
    #expect(gap(12) == "About half a day before it resets")
    #expect(gap(24) == "About a day before it resets")
    #expect(gap(51) == "About 2 days before it resets")
    #expect(Words.outlook(.lasts(spare: 0.01), now: now).1 == "With little to spare")
    #expect(Words.outlook(.usedUp(until: now + 26.83 * hour), now: now, clock: london) == ("Used up", "Back Thu 1:30 PM"))
    #expect(Words.outlook(.usedUp(until: nil), now: now) == ("Used up", nil))
    #expect(Words.outlook(.unknown("Checking"), now: now) == ("Checking", nil))
}

// MARK: Summaries

@Test func nothingToSay() {
    let none = Said("No tools yet", "Add a tool to see what’s left")
    #expect(note([]) == none && note([], .hourly) == none)
    let old = [week(.claude, 0.9, state: .stale(.web, since: now - 1.5 * hour)), week(.muse, 0, state: .stale(.web, since: now - 3 * hour))]
    let stale = Said("Readings are out of date", "Last read 9:10 AM")
    #expect(note(old) == stale)
    #expect(note([tool(.claude, state: .checking), week(.muse, 0.4, state: .needsSignIn)])?.title == "Checking your tools")
    #expect(note([tool(.claude, state: .offline)])?.title == "You’re offline")
    #expect(note([tool(.claude, state: .needsSignIn), tool(.muse, state: .notInstalled)]) == Said("Sign in to see what’s left", "Claude needs you to sign in"))
    #expect(note([tool(.claude, state: .failed(.web))])?.title == "No readings yet")
    #expect(note([week(.claude, 0.4, -1)])?.title == "Waiting for fresh readings")
    #expect(note([week(.muse, 0.5)], .hourly) == Said("No hourly limits", "None of your tools has one"))
    // One fresh reading is enough for a number, even an empty one
    #expect(note([week(.claude, 0, 26.83), week(.muse, 0.4, state: .needsSignIn)]) == nil)
}

@Test func usedUp() {
    let empty = week(.claude, 0, 26.83), muse = week(.muse, 0.88)
    #expect(below([empty, muse, tool(.gemini, state: .needsSignIn), tool(.grok, state: .checking)]) == "Claude is used up until Thu 1:30 PM")
    #expect(below([empty, week(.gemini, 0, 20), muse]) == "Claude and Gemini are used up")
    #expect(below([empty, week(.gemini, 0, 1)]) == "Every tool is used up")
    #expect(below([empty, week(.gemini, 0, 1), week(.grok, 0, 1), muse]) == "Three tools are used up")
    // The 5 hours are empty but the week isn't
    let short = tool(.claude, short: limit("5 hours", 0, 1.83), long: limit("Weekly", 0.5, 84))
    #expect(below([short, muse]) == "Claude is used up until 12:30 PM")
    #expect(!below([short, muse], .weekly).contains("used up"))
    // Both are empty, so the later reset counts, and an empty week blocks the hours
    let both = tool(.claude, short: limit("5 hours", 0, 1.83), long: limit("Weekly", 0, 26.83))
    #expect(below([both]) == "Claude is used up until Thu 1:30 PM")
    let blocked = tool(.claude, short: limit("5 hours", 1, nil), long: limit("Weekly", 0, 26.83))
    #expect(below([blocked], .hourly) == "Claude is used up until Thu 1:30 PM")
    #expect(below([week(.claude, 0, nil), muse]) == "Claude is used up")
}

@Test func runningOut() {
    // The outlook is set by hand so the words don't depend on the pace
    func out(_ service: Service, _ from: Double, _ to: Double, reset: Double) -> ToolRow {
        var row = week(service, 0.3, reset)
        row.outlook = .runsOut(now + from * hour ... now + to * hour, reset: now + reset * hour)
        return row
    }
    let claude = out(.claude, 18.4, 25, reset: 26.83), grok = out(.grok, 55, 80, reset: 118), muse = out(.muse, 2, 5, reset: 24)
    #expect(below([grok, claude, muse]) == "Muse may run out this afternoon, and 2 more after that")
    #expect(below([grok]) == "Grok Bot may run out on Friday or Saturday")
    #expect(below([week(.claude, 0.12, 4), week(.muse, 0.18, 4)]) == "All your tools are running low")
}

@Test func neverClaimsWhatIsUnknown() {
    let good = week(.claude, 0.9)
    #expect(below([good]) == "Claude should last until it resets")
    #expect(below([good, week(.muse, 0.8)]) == "Both tools should last until they reset")
    let doubts = [week(.muse, 0.8, nil), week(.muse, 0.48), week(.muse, 0.9, 166), week(.muse, 0.8, state: .stale(.web, since: now)),
                  tool(.muse, state: .needsSignIn), tool(.muse, state: .checking), tool(.muse, state: .failed(.web))]
    for doubt in doubts { #expect(below([good, doubt]) == "Claude should last until it resets") }
    #expect(below([week(.muse, 0.8, nil), week(.claude, 0.9, nil)]) == "Too early to tell if they will last")
    // Tools that have no limit to show don't spoil it
    #expect(below([good, week(.gemini, 0.8), tool(.muse, state: .notInstalled), tool(.duet)]) == "Both tools should last until they reset")
}

// MARK: Dashboard

@Test @MainActor func menuBarNumber() {
    let chat = tool(.codex, short: limit("5 hours", 0.1, 2), long: limit("Weekly", 0.7, 84))
    let muse = week(.muse, 0.9), old = week(.gemini, 0.02, state: .needsSignIn)
    let dashboard = board([chat, muse, old, tool(.grok, state: .checking)])
    // The lowest tool unless the person chose otherwise, so a high average never hides a tool that is running out
    #expect(dashboard.prefs.mode == .lowest && dashboard.menuText == "10%")
    dashboard.prefs.mode = .average
    #expect(dashboard.menuText == "80%")
    dashboard.prefs.mode = .one
    #expect(dashboard.menuText == "10%")
    dashboard.prefs.chosen = "Muse"
    #expect(dashboard.menuText == "90%")
    dashboard.prefs.chosen = "Grok Bot"
    #expect(dashboard.menuText == "–")
    #expect(board([]).menuText == "–")
}

@Test @MainActor func sorting() {
    var claude = tool(.claude, short: limit("5 hours", 0.9, 1), long: limit("Weekly", 0.5, 100))
    claude.outlook = .lasts(spare: 0.1)
    var gemini = tool(.gemini, short: limit("5 hours", 0.3, 4), long: limit("Weekly", 0.8, 50))
    gemini.outlook = .runsOut(now + hour ... now + 2 * hour, reset: now + 50 * hour)
    let empty = week(.muse, 0, 120), out = tool(.codex, state: .needsSignIn), expired = week(.grok, 0.01, -1)
    let dashboard = board([out, expired, claude, gemini, empty])
    func order(_ sort: LimitsKit.SortOrder, _ filter: LimitFilter = .all) -> [String] {
        dashboard.prefs.sort = sort; dashboard.filter = filter
        return dashboard.rows.map(\.name)
    }
    #expect(order(.least) == ["Muse", "Gemini", "Claude", "ChatGPT", "Grok Bot"])
    #expect(order(.least, .weekly) == ["Muse", "Claude", "Gemini", "Grok Bot"])
    #expect(order(.least, .hourly) == ["Gemini", "Claude"])
    #expect(order(.soonest) == ["Muse", "Gemini", "Claude", "ChatGPT", "Grok Bot"])
    #expect(order(.reset) == ["Gemini", "Claude", "Muse", "ChatGPT", "Grok Bot"])
    #expect(order(.reset, .hourly) == ["Claude", "Gemini"])
    #expect(order(.name) == ["Claude", "Gemini", "Muse", "ChatGPT", "Grok Bot"])
    #expect(order(.mine, .daily) == [])
}

@Test @MainActor func moving() {
    let demo = Dashboard.demo()
    demo.move("Claude", to: 0); demo.move("Nobody", to: 1); demo.move("Claude", to: 6)
    #expect(demo.prefs.sort == .least && demo.prefs.order.isEmpty)
    demo.move("Muse", to: 0)
    #expect(demo.prefs.sort == .mine)
    #expect(demo.rows.map(\.name) == ["Muse", "Claude", "Gemini", "Grok Bot", "Claude Duet", "ChatGPT"])
    // Only the hourly tools trade places
    demo.filter = .hourly
    demo.move("ChatGPT (Codex limits)", to: 0)
    #expect(demo.rows.map(\.name) == ["ChatGPT", "Claude", "Gemini"])
    demo.filter = .all
    #expect(demo.rows.map(\.name) == ["Muse", "ChatGPT", "Claude", "Grok Bot", "Claude Duet", "Gemini"])
    demo.prefs.hidden = ["Claude"]
    demo.move("Gemini", to: 0)
    demo.prefs.hidden = []
    #expect(demo.rows.map(\.name) == ["Gemini", "Muse", "Claude", "ChatGPT", "Grok Bot", "Claude Duet"])
    // A saved row that is missing right now keeps its place
    demo.prefs.order.insert("AntigravityGemini", at: 1)
    demo.move("Claude Duet", to: 0)
    #expect(demo.prefs.order.firstIndex(of: "AntigravityGemini") == 1)
}

@Test @MainActor func liveRows() throws {
    let codex = try Reading([limit("5 hours", 0.4, 2), limit("Weekly", 0.7, 84)], at: now)
    let pools = try Reading([limit("Gemini 5 hours", 0.9, 2), limit("Gemini weekly", 0.6, 84), limit("Claude and GPT weekly", 0.2, 84)], at: now)
    let dashboard = try live([.codex: .ready(codex, failure: nil), .antigravity: .ready(pools, failure: nil),
                              .gemini: .needsSignIn(last: codex), .muse: .ready(codex, failure: .web)])
    let tools = Dictionary(uniqueKeysWithValues: dashboard.tools.map { ($0.id, $0) })
    let chat = try #require(tools["ChatGPT (Codex limits)"]), pool = try #require(tools["AntigravityGemini"])
    #expect(chat.short?.name == "5 hours" && chat.long?.name == "Weekly" && chat.outlook == Forecast.outlook(chat.long, samples: [], state: .ok, now: now))
    #expect(pool.name == "Antigravity, Gemini" && pool.short?.name == "5 hours" && pool.long?.name == "Weekly" && pool.others.isEmpty)
    #expect(tools["Muse"]?.state == .stale(.web, since: now) && tools["Gemini"]?.state == .needsSignIn && tools["Claude"]?.state == .offline)
    dashboard.prefs.mode = .average
    #expect(dashboard.menuText == "55%") // 70, 60, 20 and 70, without the signed out Gemini
    // The id doesn't depend on which limits a reading has
    let only = try live([.codex: .ready(Reading([limit("5 hours", 0.4, 2)], at: now), failure: nil)])
    #expect(only.tools.contains { $0.id == "ChatGPT (Codex limits)" && $0.long == nil })
}

@Test @MainActor func recording() throws {
    let file = scratch(), history = History(file: file)
    let reading = try Reading([limit("Weekly", 0.7, 84)], at: now)
    let dashboard = try live([.muse: .ready(reading, failure: nil), .claude: .ready(reading, failure: .web)], history: history)
    dashboard.recordHistory()
    #expect(history.samples("Muse") == [Sample(at: now, share: 0.7)] && history.samples("Claude").isEmpty)
    #expect(dashboard.tools.first { $0.id == "Muse" }?.samples.count == 1)
    let demo = Dashboard.demo()
    demo.recordHistory()
    #expect(demo.history.samples("Claude").isEmpty)
}
