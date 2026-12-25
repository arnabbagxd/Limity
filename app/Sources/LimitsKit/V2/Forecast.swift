import Foundation

enum Forecast {
    /// Straight-line estimate of when a limit runs out, from measured use only.
    ///
    /// Two paces are used: the average since the period began, and that average mixed half and half with the recent pace
    /// (the last seventh of the period, so a full day for a week). Each side is then widened by 15%.
    /// `runsOut` needs even the slow end to come before the reset. When the middle says it runs out but the slow end
    /// says it lasts, the answer is "Could go either way" and nothing warns.
    /// `began` is when the limit was last refilled, if that wasn't at the start of its period.
    static func outlook(_ window: Window?, samples: [Sample], state: RowState, now: Date, began: Date? = nil) -> Outlook {
        guard let window else { return .unknown("No reading yet") }
        guard !window.expired(now) else { return .unknown("Waiting for a fresh reading") }
        let left = window.remaining.share
        switch state {
        case .ok: break
        case .offline: return .unknown("Offline")
        case .checking: return .unknown("Checking")
        case .needsSignIn: return .unknown("Sign in to see an estimate")
        default: return .unknown("Waiting for a fresh reading")
        }
        if left <= 0 { return .usedUp(until: window.resetsAt) }
        guard let reset = window.resetsAt else { return .unknown(left >= 1 ? "Not started" : "No reset time to go by") }
        guard let period = Window.period(window.name) else { return .unknown("Limit length isn’t known") }
        if left >= 1 { return .unknown("Not used yet") }
        let start = max(reset - period, began ?? .distantPast)
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= period * 0.03 else { return .unknown("Not enough use yet to estimate") }

        // After a refill the limit may not have started from 100%.
        let first = began == nil ? 1 : samples.first { $0.at >= start }?.share ?? 1
        guard first > left else { return .unknown("Not enough use yet to estimate") }
        let average = (first - left) / elapsed
        let mixed = recent(samples, left: left, start: start, now: now, span: period / 7).map { (average + $0) / 2 } ?? average
        let fast = max(average, mixed) * 1.15, slow = min(average, mixed) / 1.15
        let spare = left - (average + mixed) / 2 * reset.timeIntervalSince(now)
        if spare > 0 { return .lasts(spare: spare) }
        let latest = now + left / slow
        guard latest < reset else { return .unknown("Could go either way") }
        return .runsOut(now + left / fast ... latest, reset: reset)
    }

    /// Share used per second lately, or nil when the samples cover too little time to say.
    private static func recent(_ samples: [Sample], left: Double, start: Date, now: Date, span: TimeInterval) -> Double? {
        let period = samples.filter { $0.at >= start && $0.at <= now && $0.share >= left }
        guard let from = period.last(where: { $0.at <= now - span }) ?? period.first else { return nil }
        let time = now.timeIntervalSince(from.at)
        return time >= span / 3 ? (from.share - left) / time : nil
    }
}

/// Writes times the way this Mac shows them. Day names are English, like the rest of the app.
struct WallClock {
    var zone = TimeZone.autoupdatingCurrent
    var twentyFour = [.zeroToTwentyThree, .oneToTwentyFour].contains(Locale.autoupdatingCurrent.hourCycle)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private static let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                                 "October", "November", "December"]

    /// Services report resets a few seconds off the minute.
    func rounded(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded() * 60)
    }

    func hour(_ date: Date) -> Int { calendar.component(.hour, from: date) }

    /// Calendar days from now, 0 for today
    func distance(_ date: Date, from now: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "1:30 PM", "6 PM" or "13:30"
    func time(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: rounded(date))
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        let tail = String(format: ":%02d", minute)
        if twentyFour { return String(format: "%02d", hour) + tail }
        return "\((hour + 11) % 12 + 1)" + (minute == 0 ? "" : tail) + (hour < 12 ? " AM" : " PM")
    }

    /// "Thu", "today", or "Wed 30 Dec" when a day name alone could mean two days
    func day(_ date: Date, now: Date, long: Bool = false) -> String {
        let away = distance(date, from: now)
        if away == 0 { return "today" }
        let c = calendar.dateComponents([.weekday, .day, .month], from: date)
        func cut(_ name: String) -> String { long ? name : String(name.prefix(3)) }
        let name = cut(Self.days[(c.weekday ?? 1) - 1])
        return abs(away) <= 6 ? name : "\(name) \(c.day ?? 1) \(cut(Self.months[(c.month ?? 1) - 1]))"
    }

    /// "12:30 PM" today, "midnight" tonight, "Thu 1:30 PM", "Wed 30 Dec, 9 AM"
    func moment(_ date: Date, now: Date) -> String {
        let date = rounded(date), away = distance(date, from: now)
        if away == 0 { return time(date) }
        if away == 1, calendar.dateComponents([.hour, .minute], from: date) == DateComponents(hour: 0, minute: 0) { return "midnight" }
        return day(date, now: now) + (abs(away) > 6 ? ", " : " ") + time(date)
    }

    /// "at 12:30 PM" today, "at midnight" tonight, "Thursday at 1:30 PM"
    func spoken(_ date: Date, now: Date) -> String {
        let date = rounded(date), short = moment(date, now: now)
        if short == "midnight" || distance(date, from: now) == 0 { return "at " + short }
        return day(date, now: now, long: true) + " at " + time(date)
    }

    /// "Thu morning", "Fri or Sat", "this evening", "Fri to Sun"
    func stretch(_ range: ClosedRange<Date>, now: Date, long: Bool = false, on: Bool = false) -> String {
        let from = rounded(range.lowerBound)
        // A range that ends at noon is still the morning.
        let to = max(from, rounded(range.upperBound) - 60)
        let a = distance(from, from: now), b = distance(to, from: now)
        let first = day(from, now: now, long: long), last = day(to, now: now, long: long)
        let lead = on && a > 0 ? "on " : ""
        if a == b {
            let part = part(from)
            guard part == self.part(to) else { return (a > 0 && long ? "on " : "") + first }
            if a == 0 { return part == "night" ? "tonight" : part == "early" ? "early this morning" : "this " + part }
            return part == "early" ? "early " + lead + first : lead + first + " " + part
        }
        if b == a + 1 { return (a > 0 && long ? "on " : "") + first + " or " + last }
        if a == 0 { return "by " + last }
        return long ? "between \(first) and \(last)" : "\(first) to \(last)"
    }

    private func part(_ date: Date) -> String {
        switch hour(date) {
        case ..<5: "early"
        case ..<12: "morning"
        case ..<17: "afternoon"
        case ..<21: "evening"
        default: "night"
        }
    }
}

/// Text about the tools and their limits
enum Words {
    // MARK: Main window

    /// What the header says when there is no fresh number to show, or nil
    static func note(_ tools: [ToolRow], filter: LimitFilter = .all, now: Date, clock: WallClock = WallClock()) -> (String, String)? {
        let rows = tools.filter { $0.matches(filter) }
        let read = rows.filter { $0.counts && $0.window(filter, now) != nil }
        return read.contains { $0.state == .ok } ? nil : nothing(tools, rows, read, filter, now, clock)
    }

    /// One line under the number: what is used up, else what may run out, else that all is well.
    static func subline(_ tools: [ToolRow], filter: LimitFilter = .all, now: Date, clock: WallClock = WallClock()) -> String {
        let rows = tools.filter { $0.matches(filter) }
        let read = rows.filter { $0.counts && $0.window(filter, now) != nil }
        let used = read.filter { !$0.empty(filter, now).isEmpty }
        if used.count == 1 {
            return "\(used[0].name) is used up" + (used[0].back(filter, now).map { " until " + clock.moment($0, now: now) } ?? "")
        }
        if !used.isEmpty {
            return used.count == rows.count ? "Every tool is used up"
                : (used.count == 2 ? list(used.map(\.name)) : "\(count(used.count)) tools") + " are used up"
        }

        var short: [(name: String, range: ClosedRange<Date>)] = [], lasting: [String] = []
        var known = 0
        for row in rows {
            switch row.outlook(filter, now) {
            case .runsOut(let range, _) where row.counts: short.append((row.name, range))
            case .lasts where row.counts: lasting.append(row.name); known += 1
            default:
                // A full limit that hasn't started can't run out early. Tools that never show a limit don't count either way.
                let fresh = row.state == .ok && row.window(filter, now).map { $0.remaining.share >= 1 && $0.resetsAt == nil } == true
                if fresh || row.silent { known += 1 }
            }
        }
        short.sort { ($0.range.lowerBound, $0.name) < ($1.range.lowerBound, $1.name) }
        if let first = short.first {
            let start = "\(first.name) may run out \(clock.stretch(first.range, now: now, long: true))"
            switch short.count {
            case 1: return start
            case 2: return start + ", and \(short[1].name) \(clock.stretch(short[1].range, now: now, long: true, on: true))"
            default: return start + ", and \(short.count - 1) more after that"
            }
        }
        if read.count > 1, read.allSatisfy({ $0.window(filter, now)!.low }) { return "All your tools are running low" }
        if filter == .all, lasting.count > 1, known == rows.count {
            let limited = rows.count { !$0.silent }
            return (limited == 2 ? "Both tools" : "All \(limited) tools") + " should last until they reset"
        }
        // A day that ends at midnight is said that way.
        let tonight = filter == .daily && !lasting.isEmpty && rows.allSatisfy { row in
            !lasting.contains(row.name) || row.window(filter, now)?.resetsAt.map { clock.moment($0, now: now) } == "midnight"
        }
        let one = tonight ? "until midnight" : "until it resets", many = tonight ? "until midnight" : "until they reset"
        return switch lasting.count {
        case 0: read.count == 1 ? "Too early to tell if it will last" : "Too early to tell if they will last"
        case 1: (tonight && rows.count == 1 ? "It" : lasting[0]) + " should last " + one
        case 2: "\(Words.list(lasting)) should both last " + many
        case 3: "\(Words.list(lasting)) should all last " + many
        default: "\(Words.count(lasting.count)) tools should last " + many
        }
    }

    /// Both lines of the header, about the tool the menu bar shows: "Claude is lowest, with 14% left this week".
    /// `lead` has a reading. `chosen` is true when the person picked it, so it may not be the lowest.
    /// The same on every tab, so the line below never seems to disagree with the title.
    static func headline(_ tools: [ToolRow], lead: ToolRow, chosen: Bool, now: Date,
                         clock: WallClock = WallClock()) -> (String, String) {
        let read = tools.filter { $0.counts && $0.left(now) != nil }
        var below = subline(tools, now: now, clock: clock)
        guard let limit = lead.tightest(now) else { return (lead.name, below) }

        let used = read.filter { !$0.empty(.all, now).isEmpty }
        if !lead.empty(.all, now).isEmpty {
            let together = chosen ? [lead] : used
            below = usedUp(tools, read, together, now, clock)
            if together.count == 1 { return (lead.name + " is used up", below) }
            if together.count == tools.count { return ("Every tool is used up", below) }
            return ((together.count == 2 ? list(together.map(\.name)) : "\(count(together.count)) tools") + " are used up", below)
        }

        for start in [lead.name + " may run out", lead.name + " should last"] where below.hasPrefix(start) {
            below = "It" + below.dropFirst(lead.name.count)
        }
        let percent = WindowWords.percent(limit.remaining.share)
        if chosen || read.count == 1 { return ("\(percent) left on \(lead.name)", below) }
        if percent == "100%" { return ("100% left on " + (read.count == tools.count ? "all your tools" : "\(read.count) of your \(tools.count) tools"), below) }
        if limit.brief, let reset = limit.resetsAt {
            // What may run out this week isn't what the number above is about.
            let name = limit.daily ? "daily" : limit.name.replacing(/\ hours?$/, with: "-hour").replacing(/\ min$/, with: "-minute")
            below = "Its \(name) limit resets " + clock.spoken(reset, now: now)
        }
        return ("\(lead.name) is lowest, with \(percent) left" + span(limit), below)
    }

    /// " this week", or nothing when the name of the limit doesn't say how long it lasts
    private static func span(_ limit: Window) -> String {
        if limit.brief { return limit.daily ? " today" : " right now" }
        return switch Window.period(limit.name) {
        case 168 * 3600: " this week"
        case 30 * 86400: " this month"
        default: ""
        }
    }

    /// "It’s back Thursday at 1:30 PM. Your other 5 tools still have some left"
    private static func usedUp(_ tools: [ToolRow], _ read: [ToolRow], _ used: [ToolRow], _ now: Date, _ clock: WallClock) -> String {
        var parts: [String] = []
        let back = used.compactMap { row in row.back(.all, now).map { (name: row.name, date: $0) } }.min { $0.date < $1.date }
        if let back {
            parts.append((used.count == 1 ? "It’s back " : back.name + " is back first, ") + clock.spoken(back.date, now: now))
        }
        let names = Set(used.map(\.id))
        let others = tools.filter { !names.contains($0.id) && !$0.silent }
        let left = read.filter { !names.contains($0.id) && $0.empty(.all, now).isEmpty }
        if left.count == 1 { parts.append(left[0].name + " still has some left") }
        else if left.count > 1 {
            parts.append((left.count == others.count ? "Your other \(left.count)" : "\(left.count) of your other \(others.count)") + " tools still have some left")
        }
        return parts.isEmpty ? "No reset time yet" : parts.joined(separator: ". ")
    }

    // MARK: One tool

    /// First line of the Outlook column, then an optional second line
    static func outlook(_ outlook: Outlook, now: Date) -> (String, String?) { self.outlook(outlook, now: now, clock: WallClock()) }

    static func outlook(_ outlook: Outlook, now: Date, clock: WallClock) -> (String, String?) {
        switch outlook {
        case .unknown(let why): return (why, nil)
        case .lasts(let spare):
            let percent = Int((spare * 20 + 1e-9).rounded()) * 5
            return ("Lasts until it resets", percent < 5 ? "With little to spare" : "About \(percent)% to spare")
        case .runsOut(let range, let reset):
            let gap = gap(range, reset)
            return ("May run out " + clock.stretch(range, now: now), gap.prefix(1).uppercased() + gap.dropFirst())
        case .usedUp(let until): return ("Used up", until.map { "Back " + clock.moment($0, now: now) })
        }
    }

    /// The Outlook column when the list shows only one kind of limit.
    static func outlook(_ row: ToolRow, filter: LimitFilter, now: Date, clock: WallClock = WallClock()) -> (String, String?) {
        let outlook = row.outlook(filter, now)
        guard filter == .hourly || filter == .daily, let short = row.short else { return self.outlook(outlook, now: now, clock: clock) }
        let long = row.state == .ok ? row.long.flatMap { $0.expired(now) ? nil : $0 } : nil
        let name = long?.name == "Weekly" ? "Weekly limit" : "Longer limit"
        if let long, long.remaining.share <= 0 {
            return (name + " is used up", long.resetsAt.map { "Back " + clock.moment($0, now: now) })
        }
        let warning = long.flatMap { $0.low ? "\(name) is low, \($0.percent) left" : nil }
        if row.state == .ok, short.remaining.share >= 1, short.resetsAt == nil {
            return ("Ready to start", warning ?? (short.daily ? "The day begins when you use it" : "The \(short.name) begin when you use it"))
        }
        if case .lasts = outlook { return ("Lasts until it resets", warning) }
        return self.outlook(outlook, now: now, clock: clock)
    }

    /// "Resets Thu 1:30 PM", "Resets 12:30 PM" today, or "Not started"
    static func reset(_ window: Window, now: Date) -> String { reset(window, now: now, clock: WallClock()) }

    static func reset(_ window: Window, now: Date, clock: WallClock) -> String {
        guard let date = window.resetsAt else { return "Not started" }
        return date <= now ? "Reset due" : "Resets " + clock.moment(date, now: now)
    }

    /// "Likely empty between 5 AM and noon"
    static func likelyEmpty(_ range: ClosedRange<Date>, now: Date, clock: WallClock = WallClock()) -> String {
        let one = clock.rounded(range.lowerBound), two = clock.rounded(range.upperBound)
        func time(_ date: Date) -> String {
            let text = clock.time(date)
            return text == "12 PM" ? "noon" : text == "12 AM" ? "midnight" : text
        }
        guard clock.distance(one, from: now) != clock.distance(two, from: now) else {
            return "Likely empty between \(time(one)) and \(time(two))"
        }
        return "Likely empty between \(clock.day(one, now: now)) \(clock.time(one)) and \(clock.day(two, now: now)) \(clock.time(two))"
    }

    // MARK: Pieces

    static func middle(_ range: ClosedRange<Date>) -> Date {
        range.lowerBound + range.upperBound.timeIntervalSince(range.lowerBound) / 2
    }

    /// "a few hours before it resets", measured from the middle of the range
    static func gap(_ range: ClosedRange<Date>, _ reset: Date) -> String {
        let hours = reset.timeIntervalSince(middle(range)) / 3600
        let length = switch hours {
        case ..<1.5: "shortly"
        case ..<10: "a few hours"
        case ..<18: "about half a day"
        case ..<36: "about a day"
        default: "about \(Int((hours / 24).rounded())) days"
        }
        return length + " before it resets"
    }

    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }

    static func count(_ number: Int) -> String {
        let words = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        return words.indices.contains(number) ? words[number] : "\(number)"
    }

    private static func nothing(_ tools: [ToolRow], _ rows: [ToolRow], _ read: [ToolRow], _ filter: LimitFilter,
                                _ now: Date, _ clock: WallClock) -> (String, String) {
        if tools.isEmpty { return ("No tools yet", "Add a tool to see what’s left") }
        let old = read.compactMap { row -> Date? in if case .stale(_, let since) = row.state { since } else { nil } }.max()
        if let old { return ("Readings are out of date", "Last read " + clock.moment(old, now: now)) }
        if rows.isEmpty, tools.contains(where: { $0.short != nil || $0.long != nil }) {
            return ("No \(filter.rawValue.lowercased()) limits", "None of your tools has one")
        }
        if tools.contains(where: { $0.state == .checking }) { return ("Checking your tools", "This takes a few seconds") }
        if tools.contains(where: { $0.state == .offline }) { return ("You’re offline", "Readings come back when you’re online") }
        if rows.contains(where: { $0.counts && ($0.short != nil || $0.long != nil) }) {
            return ("Waiting for fresh readings", "A limit has just reset")
        }
        let out = tools.filter { $0.state == .needsSignIn }
        if !out.isEmpty {
            return ("Sign in to see what’s left", out.count == 1 ? "\(out[0].name) needs you to sign in" : "\(count(out.count)) tools need you to sign in")
        }
        return ("No readings yet", "Your tools couldn’t be read")
    }
}
