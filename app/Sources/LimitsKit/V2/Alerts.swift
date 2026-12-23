import Foundation

/// Notices when any one limit was refilled, which the average hardly shows.
struct Refills {
    private var levels: [String: Double] = [:]

    mutating func found(in rows: [ToolRow]) -> Bool {
        var found = false
        for row in rows where row.state == .ok {
            for window in [row.short, row.long].compactMap({ $0 }) {
                let key = row.id + "|" + window.name, share = window.remaining.share
                if let old = levels.updateValue(share, forKey: key), share - old > 0.3 { found = true }
            }
        }
        return found
    }
}

struct AlertEvent {
    /// Most urgent first
    enum Kind: Int { case out, low, signedOut, bank, back, reset }
    let kind: Kind
    let tool: String
    var percent = ""
    let title: String
    let text: String
    /// The id of a tool typed in by hand
    var hand: String?

    var mood: CatMood {
        switch kind {
        case .out: .sad
        case .low: .worried
        case .signedOut: .asleep
        case .bank: .curious
        case .back, .reset: .happy
        }
    }
}

/// Decides what is worth an alert: at most one per tool, limit, kind and period.
@MainActor final class Alerts {
    struct Choices {
        var low = false, back = false, bank = false, signOut = false
        static let all = Choices(low: true, back: true, bank: true, signOut: true)
    }
    private struct Mark: Codable {
        var reset: Date?
        /// Alerts already given this period
        var low = false, out = false, back = false
        /// Used up, and not yet available again
        var empty = false
    }
    private struct Memory: Codable {
        var marks: [String: Mark] = [:]
        /// Services that have been read, so signing out is a change
        var working: Set<String> = []
    }

    private let defaults: UserDefaults
    private var memory: Memory

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        memory = defaults.data(forKey: "alerts").flatMap { try? JSONDecoder().decode(Memory.self, from: $0) } ?? Memory()
    }

    func review(_ rows: [ToolRow], _ choices: Choices, now: Date, clock: WallClock = WallClock()) -> [AlertEvent] {
        var events: [AlertEvent] = []
        for row in rows where row.state == .ok {
            events += limits(row, rows, choices, now, clock)
            if let bank = row.bank, let end = bank.expiry, end > now, end.timeIntervalSince(now) <= 48 * 3600 {
                var mark = mark(row.id + "|bank", end)
                if choices.bank && !mark.low { events.append(.bank(row, bank, end, now, clock)); mark.low = true }
                memory.marks[row.id + "|bank"] = mark
            }
        }
        events += signOuts(rows, choices)
        return finish(events)
    }

    /// Tools typed in by hand. Their numbers only change when the person saves one, or when a reset passes.
    func review(byHand tools: [HandTool], _ choices: Choices, now: Date, clock: WallClock = WallClock()) -> [AlertEvent] {
        var events: [AlertEvent] = []
        let keys = Set(tools.map { Self.hand + $0.id })
        memory.marks = memory.marks.filter { !$0.key.hasPrefix(Self.hand) || keys.contains($0.key) }
        for tool in tools {
            let key = Self.hand + tool.id
            var mark = memory.marks[key] ?? Mark()
            // A corrected date is still the same period. A new one starts once the old reset has passed, or a balance was filled up.
            if let old = mark.reset, old <= now, tool.resetsAt != old { mark = Mark() }
            if tool.period == .never, tool.left > 0.2 { mark = Mark() }
            mark.reset = tool.resetsAt
            if let window = tool.window(now) {
                if choices.low, tool.left <= 0, !mark.out {
                    events.append(.out(tool, now, clock))
                    mark.out = true; mark.low = true
                } else if choices.low, window.low, !mark.low {
                    events.append(.low(tool, window, now, clock))
                    mark.low = true
                }
            } else if !mark.back {
                // Remembered even when alerts are off, so turning them on never brings up an old reset.
                if choices.back { events.append(.reset(tool)) }
                mark.back = true
            }
            memory.marks[key] = mark
        }
        return finish(events)
    }
    private static let hand = "hand|"

    private func finish(_ events: [AlertEvent]) -> [AlertEvent] {
        defaults.set(try? JSONEncoder().encode(memory), forKey: "alerts")
        return events.sorted { $0.kind.rawValue < $1.kind.rawValue }
    }

    private func limits(_ row: ToolRow, _ rows: [ToolRow], _ choices: Choices, _ now: Date, _ clock: WallClock) -> [AlertEvent] {
        // Longest first, because it decides when the tool is really back.
        let active = [row.long, row.short].compactMap { $0 }.filter { !$0.expired(now) }
        let blocked = active.contains { $0.remaining.share <= 0 }
        var marks = active.map { mark(row.id + "|" + $0.name, $0.resetsAt) }
        let wasBlocked = zip(active, marks).contains { $0.remaining.share <= 0 && $1.out }
        var out = false, back = false, events: [AlertEvent] = []
        for (index, window) in active.enumerated() {
            if window.remaining.share <= 0 {
                marks[index].empty = true
                guard choices.low, !marks[index].out else { continue }
                // A second empty limit changes nothing for someone who already can't use the tool.
                if !out && !wasBlocked { events.append(.out(row, rows, now, clock)); out = true }
                marks[index].out = true
                marks[index].low = true
                continue
            }
            if marks[index].empty && !blocked {
                if choices.back && !marks[index].back {
                    if !back { events.append(.back(row, window)); back = true }
                    marks[index].back = true
                }
                marks[index].empty = false
            }
            if choices.low && window.low && !marks[index].low {
                events.append(.low(row, window, now, clock))
                marks[index].low = true
            }
            // A limit can refill before its reset date. Then it may run low and out again in the same period.
            if window.remaining.share > 0.5 {
                marks[index].low = false; marks[index].out = false; marks[index].back = false
            }
        }
        for (window, mark) in zip(active, marks) { memory.marks[row.id + "|" + window.name] = mark }
        return events
    }

    private func signOuts(_ rows: [ToolRow], _ choices: Choices) -> [AlertEvent] {
        var events: [AlertEvent] = []
        memory.working.formIntersection(rows.map(\.service.rawValue))
        for row in rows {
            if row.counts { memory.working.insert(row.service.rawValue) }
            else if row.state == .needsSignIn, memory.working.remove(row.service.rawValue) != nil, choices.signOut {
                events.append(.signedOut(row))
            }
        }
        return events
    }

    /// What is known for this period. Being used up carries over, so the next period can say it is back.
    private func mark(_ key: String, _ reset: Date?) -> Mark {
        guard var mark = memory.marks[key] else { return Mark(reset: reset) }
        // Services report the same reset a little differently each time, so allow some drift.
        if let old = mark.reset, let reset, abs(old.timeIntervalSince(reset)) >= 600 { mark = Mark(empty: mark.empty) }
        mark.reset = reset ?? mark.reset
        return mark
    }
}

// MARK: Words

extension AlertEvent {
    static func low(_ row: ToolRow, _ window: Window, _ now: Date, _ clock: WallClock) -> AlertEvent {
        let title = "\(row.name) has \(window.percent) left"
        let span = window.name == "Weekly" ? " this week" : window.daily ? " today" : window.hourly ? " of its \(window.name)" : ""
        let outlook = window.name == row.long?.name ? row.outlook : row.outlook(.hourly, now)
        let text = if case .runsOut(let range, _) = outlook { "It may run out " + clock.stretch(range, now: now, long: true) }
            else { window.resetsAt.map { "It resets " + when($0, now, clock) } ?? "No reset time yet" }
        return AlertEvent(kind: .low, tool: row.name, percent: window.percent, title: title + span, text: text)
    }

    static func out(_ row: ToolRow, _ rows: [ToolRow], _ now: Date, _ clock: WallClock) -> AlertEvent {
        let others = rows.filter { $0.id != row.id && $0.state == .ok && ($0.left(now) ?? 0) > 0.2 }
            .sorted { ($1.left(now)!, $0.name) < ($0.left(now)!, $1.name) }
        let room = others.first.map { others.count == 1 ? "\($0.name) has \($0.tightest(now)!.percent) left" : "\($0.name) has the most left" }
        let back = row.back(.all, now).map { "Back " + when($0, now, clock) }
        let text = [back, room].compactMap { $0 }.joined(separator: ". ")
        return AlertEvent(kind: .out, tool: row.name, title: "\(row.name) is used up", text: text.isEmpty ? "No reset time yet" : text)
    }

    static func back(_ row: ToolRow, _ window: Window) -> AlertEvent {
        let name = window.name == "Weekly" ? "weekly limit" : window.daily ? "daily limit"
            : window.hourly ? window.name.replacingOccurrences(of: " hours", with: "-hour") + " limit"
            : window.name == "Credit" ? "credit" : "limit"
        return AlertEvent(kind: .back, tool: row.name, title: "\(row.name) is back", text: "Your \(name) just reset")
    }

    static func bank(_ row: ToolRow, _ bank: Bank, _ end: Date, _ now: Date, _ clock: WallClock) -> AlertEvent {
        // One banked reset can carry its own title after a dot.
        let label = bank.label.hasPrefix("1 ") ? "banked reset" : bank.label
        let format = Date.VerbatimFormatStyle(format: "\(weekday: .wide) \(day: .defaultDigits) \(month: .wide)",
                                              locale: Locale(identifier: "en_GB"), timeZone: clock.zone, calendar: Calendar(identifier: .gregorian))
        let day = clock.distance(end, from: now) == 0 ? "today at " + clock.time(end) : end.formatted(format)
        return AlertEvent(kind: .bank, tool: row.name, title: "Use your \(label)",
                          text: (label == "banked reset" ? "It expires " : "They expire ") + day)
    }

    static func signedOut(_ row: ToolRow) -> AlertEvent {
        AlertEvent(kind: .signedOut, tool: row.service.short, title: "\(row.service.short) signed you out",
                   text: "Sign in again to update its number")
    }

    static func low(_ tool: HandTool, _ window: Window, _ now: Date, _ clock: WallClock) -> AlertEvent {
        let span = tool.period == .hours ? " of its 5 hours" : ToolPageText.span(window.name)
        return AlertEvent(kind: .low, tool: tool.name, percent: window.percent, title: "\(tool.name) has \(window.percent) left" + span,
                          text: tool.resetsAt.map { "It resets " + when($0, now, clock) } ?? "It doesn’t reset", hand: tool.id)
    }

    static func out(_ tool: HandTool, _ now: Date, _ clock: WallClock) -> AlertEvent {
        AlertEvent(kind: .out, tool: tool.name, title: "\(tool.name) is used up",
                   text: tool.resetsAt.map { "Back " + when($0, now, clock) } ?? "It doesn’t reset", hand: tool.id)
    }

    static func reset(_ tool: HandTool) -> AlertEvent {
        AlertEvent(kind: .reset, tool: tool.name, title: "\(tool.name) has reset", text: "Type in what’s left now", hand: tool.id)
    }

    /// One alert for several events, when there is no room to show each.
    static func summary(_ events: [AlertEvent]) -> (title: String, text: String) {
        guard events.count > 1, let first = events.first else { return (events.first?.title ?? "", events.first?.text ?? "") }
        let count = events.count
        let title = if events.contains(where: { $0.kind != first.kind }) { "\(count) more changes" } else {
            switch first.kind {
            case .low: "\(count) limits are low"
            case .out: "\(count) tools are used up"
            case .back: "\(count) tools are back"
            case .reset: "\(count) tools have reset"
            case .bank: "\(count) tools have banked resets to use"
            case .signedOut: "\(count) tools signed you out"
            }
        }
        var names: [String] = []
        for event in events {
            let name = event.percent.isEmpty ? event.tool : event.tool + " " + event.percent
            if !names.contains(name) { names.append(name) }
        }
        return (title, Words.list(names))
    }

    /// "Thursday 1:30 PM", "at 6 PM" today, "at midnight" tonight
    private static func when(_ date: Date, _ now: Date, _ clock: WallClock) -> String {
        let short = clock.moment(date, now: now)
        if clock.distance(clock.rounded(date), from: now) == 0 || short == "midnight" { return "at " + short }
        return clock.day(date, now: now, long: true) + " " + clock.time(date)
    }
}

extension Dashboard {
    /// One alert of each kind, made from the sample tools.
    func sampleAlerts() -> [AlertEvent] {
        let clock = WallClock()
        guard let claude = tools.first(where: { $0.service == .claude }), let week = claude.long,
              let gemini = tools.first(where: { $0.service == .gemini }), let bank = claude.bank, let end = bank.expiry,
              let none = try? Window(week.name, .fraction(0), week.resetsAt) else { return [] }
        var empty = claude
        empty.long = none
        return [.low(claude, week, now, clock), .out(empty, tools, now, clock), .back(claude, week),
                .bank(claude, bank, end, now, clock), .signedOut(gemini)]
    }
}
