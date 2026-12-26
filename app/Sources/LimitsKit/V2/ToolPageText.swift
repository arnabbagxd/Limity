import Foundation

/// What the page of one tool says. The estimates and most of the wording come from `Forecast`, `Words` and `WindowNote`.
struct ToolPageText: Equatable {
    var title = ""
    var line: String?
    var action: WindowNote.Action?
    /// The line is about running out, so it gets the warning icon and colour
    var warns = false
    /// When the numbers were read. Nil while they are fresh.
    var old: Old?

    enum Old: Equatable {
        case at(Date), unknown
        /// "Last read 9:10 AM"
        func note(_ now: Date) -> String {
            if case .at(let date) = self { "Last read " + WallClock().moment(date, now: now) } else { "From an earlier reading" }
        }
    }

    /// `readAt` is when the numbers were read. It matters once they can't be read again.
    @MainActor init(_ row: ToolRow, now: Date, readAt: Date? = nil, online: Bool = true) {
        let note = WindowNote(row, filter: .all, now: now, online: online)
        action = note.action
        switch row.state {
        case .checking: title = "Checking \(row.name)"; line = "This takes a few seconds"
        case .needsSignIn, .failed(.login):
            title = "Signed out of \(row.name)"
            old = readAt.map(Old.at) ?? .unknown
            line = Self.main(row, now).map { window in
                "\(WindowWords.percent(window.remaining.share)) was left when last read" + (readAt.map { " " + Self.when($0, now) } ?? "")
                    + ". Sign in to update it"
            } ?? "Sign in to see what’s left"
        case .ok: describe(row, now)
        case .stale(let issue, let since):
            describe(row, now)
            old = .at(since); warns = false
            line = "Last read " + WallClock().moment(since, now: now) + ". " + WindowWords.short(issue)
        case .offline: title = "You’re offline"; line = note.detail
        default: title = note.title; line = note.detail
        }
        // A service is checked every ten minutes, so a newer reading is still good without a connection.
        if row.state == .ok, !online, let readAt, now.timeIntervalSince(readAt) > 600 {
            old = .at(readAt); warns = false
            line = "Offline, last read " + WallClock().moment(readAt, now: now)
        }
    }

    private mutating func describe(_ row: ToolRow, _ now: Date) {
        guard let window = Self.main(row, now) else {
            if row.forecasted != nil { title = "Waiting for a fresh reading"; line = "This limit has reset since the last check" }
            else if row.silent, let note = row.note { title = note; line = "It has no limit of its own right now" }
            else { title = "No reading yet"; line = "This tool didn’t report a limit" }
            return
        }
        if !row.empty(.all, now).isEmpty {
            title = row.name + " is used up"
            line = row.back(.all, now).map { "Back " + Self.when($0, now) } ?? "No reset time yet"
            warns = true
            return
        }
        title = "\(WindowWords.percent(window.remaining.share)) left" + Self.span(window.name)
        let filter: LimitFilter = window.name == row.short?.name && row.long != nil ? (window.daily ? .daily : .hourly) : .all
        warns = row.outlook(filter, now).warns
        line = Self.outlook(row, filter, window, now)
    }

    /// The limit the title is about: the longest one, unless a shorter one is low and stops you first.
    static func main(_ row: ToolRow, _ now: Date) -> Window? {
        guard let long = row.window(.weekly, now) else { return row.window(.all, now) }
        guard let short = row.tightest(now), short.low, short.remaining.share < long.remaining.share else { return long }
        return short
    }

    private static func outlook(_ row: ToolRow, _ filter: LimitFilter, _ window: Window, _ now: Date) -> String {
        let clock = WallClock(), outlook = row.outlook(filter, now)
        let (first, second) = Words.outlook(row, filter: filter, now: now)
        let reset = window.resetsAt.map { " " + when($0, now) } ?? ""
        switch outlook {
        case .runsOut(let range, let reset):
            var time = clock.stretch(range, now: now, long: true)
            if time.hasPrefix("on ") { time.removeFirst(3) }
            let sameDay = clock.distance(range.upperBound, from: now) == clock.distance(reset, from: now)
            return "May run out \(time), " + (sameDay ? "before it resets at " + clock.time(reset) : Words.gap(range, reset) + " " + when(reset, now))
        case .lasts:
            let spare = second.map { $0.hasPrefix("With") || $0.hasPrefix("About") ? ", " + ($0.hasPrefix("About") ? "with " : "") + $0.lowercasedStart : ". " + $0 }
            return "Should last until it resets" + reset + (spare ?? "")
        case .unknown(tooEarly): return "Too early to say if it will last until it resets" + reset
        default:
            return [first, window.resetsAt == nil ? nil : "resets" + reset, second?.lowercasedStart].compactMap { $0 }.joined(separator: ", ")
        }
    }

    /// What `Forecast` says while there is too little use to go by
    static let tooEarly = "Not enough use yet to estimate"

    /// "at 1:30 PM" today, "Thursday at 1:30 PM"
    static func when(_ date: Date, _ now: Date) -> String {
        let clock = WallClock()
        if clock.moment(date, now: now) == "midnight" { return "at midnight" }
        let day = clock.distance(clock.rounded(date), from: now) == 0 ? "" : clock.day(clock.rounded(date), now: now, long: true) + " "
        return day + "at " + clock.time(date)
    }

    // MARK: Names

    private enum Length { case now, day, week, month, other }
    private static func length(_ name: String) -> Length {
        if name == "Monthly" { return .month }
        guard let period = Window.period(name) else { return .other }
        switch period / 86400 {
        case ..<1: return .now
        case 1: return .day
        case 7: return .week
        case 28...31: return .month
        default: return .other
        }
    }

    /// " this week", after "14% left"
    static func span(_ name: String) -> String {
        switch length(name) {
        case .now: " right now"
        case .day: " today"
        case .week: " this week"
        case .month: " this month"
        case .other: ""
        }
    }

    /// Above the chart
    static func heading(_ window: Window) -> String {
        switch length(window.name) {
        case .day: "Today"
        case .week: "This week"
        case .month: "This month"
        case .now, .other: "Forecast"
        }
    }

    /// Beside a limit. Where `tagged`, its own name is shown next to the number.
    static func limit(_ window: Window) -> String {
        switch length(window.name) {
        case .now: "Short limit"
        case .month: "Monthly limit"
        case .other: window.name == HandTool.Period.never.limitName ? "Credits" : "Limit"
        default: WindowWords.limit(window)
        }
    }
    static func tagged(_ window: Window) -> Bool { length(window.name) == .now }

    static func spoken(_ window: Window, now: Date, note: String? = nil) -> String {
        guard !window.expired(now) else { return "\(WindowWords.limit(window)) has reset" }
        return "\(WindowWords.limit(window)), \(WindowWords.percent(window.remaining.share)) left, "
            + (note ?? Words.reset(window, now: now)).lowercasedStart
    }

    // MARK: Details

    struct Fact: Equatable {
        let name: String, value: String
        var detail: String?
    }

    static func facts(_ row: ToolRow, extras: Extras?, cost: Cost? = nil, now: Date) -> [Fact] {
        func dollars(_ window: Window) -> Bool { if case .dollars = window.remaining { true } else { false } }
        var facts = [row.long, row.short].compactMap { $0 }.filter { !$0.expired(now) && dollars($0) }
            .map { Fact(name: $0.name, value: $0.figure) }
        facts += row.others.filter { !$0.expired(now) }.map { Fact(name: row.label(other: $0), value: $0.figure) }
        if let bank = row.bank {
            // Bank only keeps its count inside the label, such as "2 banked resets".
            let count = String(bank.label.prefix { $0.isNumber })
            facts.append(Fact(name: count == "1" ? "Banked reset" : "Banked resets",
                              value: count + (bank.expiry.map { ", use by " + WindowWords.day($0) } ?? "")))
        }
        switch extras {
        case .codex(let credits?, _): facts.append(Fact(name: "Credits", value: credits.label().replacing(" credits", with: "")))
        case .duet(let end?, _) where row.service == .duet && end > now: facts.append(Fact(name: "Offer ends", value: WindowWords.day(end)))
        default: break
        }
        if let basis = WindowChart(row, now: now)?.basis { facts.append(Fact(name: "Estimate based on", value: basis)) }
        else if row.outlook == .unknown(tooEarly) { facts.append(Fact(name: "Estimate based on", value: "Not enough history yet")) }
        if let text = cost?.text {
            facts.append(Fact(name: "Cost at API prices", value: text,
                              detail: "An estimate from \(row.service == .codex ? "Codex" : "Claude Code") on this Mac. It’s not part of your bill"))
        }
        return facts
    }
}

extension ToolPageText {
    /// For a tool the person fills in. Once its limit has reset, the old number is not used for anything.
    init(_ tool: HandTool, now: Date) {
        if let window = tool.window(now) {
            title = "\(window.percent) left" + Self.span(window.name)
            line = HandWords.age(tool, now: now) + ". It changes only when you update it"
        } else {
            title = "What’s left on \(tool.name) now?"
            line = "It reset on " + (tool.resetsAt.map { HandWords.date($0, now: now, comma: " at ") } ?? "") + ", so the \(WindowWords.percent(tool.left)) you entered is out of date"
        }
    }

    static func usagePage(_ tool: HandTool) -> URL? { tool.link ?? tool.tool?.usagePage.flatMap(HandDraft.url) }
}

private extension String {
    var lowercasedStart: String { prefix(1).lowercased() + dropFirst() }
}
