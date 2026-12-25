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
    enum Kind: Int { case out, low, early, modelOut, modelLow, signedOut, bank, back, reset }
    let kind: Kind
    let tool: String
    var percent = ""
    let title: String
    let text: String
    /// The id of a tool typed in by hand
    var hand: String?
    /// The tool to use instead
    var instead: Service?

    var mood: CatMood {
        switch kind {
        case .out, .modelOut: .sad
        case .low, .early, .modelLow: .worried
        case .signedOut: .asleep
        case .bank: .curious
        case .back, .reset: .happy
        }
    }
}

/// Decides what is worth an alert: at most one per tool, limit, kind and period.
@MainActor final class Alerts {
    struct Choices {
        var low = false, back = false, bank = false, signOut = false, early = false, model = false
        /// How much is left when "low" begins
        var level = 0.2
        static let all = Choices(low: true, back: true, bank: true, signOut: true, early: true, model: true)
    }
    private struct Mark: Codable {
        var reset: Date?
        /// Alerts already given this period
        var low = false, out = false, back = false
        /// Used up, and not yet available again
        var empty = false
        /// The level the low alert was for. Nil in what older versions saved, when it was always 20%.
        var level: Double?
        /// The reading that first said it may run out early. The next one has to agree.
        var hint: Date?
        var early: Bool?
        /// What was left at the last review
        var share: Double?

        /// Low at this level, and not yet said. Raising the level later never brings an old alert back.
        func isLow(_ window: Window, _ choices: Choices) -> Bool {
            window.remaining.share <= choices.level + 1e-9 && (!low || choices.level < (level ?? 0.2) - 1e-9)
        }
        mutating func saidLow(_ at: Double) { low = true; level = at }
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
            events += models(row, choices, now, clock)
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
                    mark.out = true; mark.saidLow(0)
                } else if choices.low, mark.isLow(window, choices) {
                    events.append(.low(tool, window, now, clock))
                    mark.saidLow(choices.level)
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
                marks[index].saidLow(0)
                continue
            }
            if marks[index].empty && !blocked {
                if choices.back && !marks[index].back {
                    if !back { events.append(.back(row, window)); back = true }
                    marks[index].back = true
                }
                marks[index].empty = false
            }
            // Refilled before its reset date
            if window.remaining.share - (marks[index].share ?? 1) > 0.3 { marks[index].early = nil; marks[index].hint = nil }
            marks[index].share = window.remaining.share
            if choices.low && marks[index].isLow(window, choices) {
                events.append(.low(row, window, among: rows, now, clock))
                marks[index].saidLow(choices.level)
            }
            if let event = early(row, window, &marks[index], choices, now, clock) { events.append(event) }
            // A limit can refill before its reset date. Then it may run low and out again in the same period.
            if window.remaining.share > 0.5 {
                marks[index].low = false; marks[index].out = false; marks[index].back = false
            }
        }
        for (window, mark) in zip(active, marks) { memory.marks[row.id + "|" + window.name] = mark }
        return events
    }

    /// Once a period, when two readings in a row say it may run out well before it resets.
    private func early(_ row: ToolRow, _ window: Window, _ mark: inout Mark, _ choices: Choices, _ now: Date, _ clock: WallClock) -> AlertEvent? {
        let outlook = window.name == row.long?.name ? row.outlook : row.outlook(window.daily ? .daily : .hourly, now)
        guard case .runsOut(let range, let reset) = outlook, let period = Window.period(window.name),
              // 12 hours for a week, half an hour for 5 hours
              reset.timeIntervalSince(Words.middle(range)) >= period / (window.brief ? 10 : 14), let read = row.readAt else {
            mark.hint = nil
            return nil
        }
        guard let first = mark.hint else { mark.hint = read; return nil }
        // A low tool has its own alert, which says the same.
        guard choices.early, read > first, mark.early != true, !mark.low, window.remaining.share > choices.level else { return nil }
        mark.early = true
        return .early(row, window, range, reset, now, clock)
    }

    private func models(_ row: ToolRow, _ choices: Choices, _ now: Date, _ clock: WallClock) -> [AlertEvent] {
        let works = row.empty(.all, now).isEmpty
        var events: [AlertEvent] = []
        for window in row.models where !window.expired(now) {
            let key = row.id + "|model|" + window.name
            var mark = mark(key, window.resetsAt)
            if choices.model, window.remaining.share <= 0 {
                if !mark.out { events.append(.model(row, window, works: works, now, clock)) }
                mark.out = true; mark.saidLow(0)
            } else if choices.model, mark.isLow(window, choices) {
                events.append(.model(row, window, works: works, now, clock))
                mark.saidLow(choices.level)
            }
            if window.remaining.share > 0.5 { mark.low = false; mark.out = false }
            memory.marks[key] = mark
        }
        return events
    }

    private func signOuts(_ rows: [ToolRow], _ choices: Choices) -> [AlertEvent] {
        var events: [AlertEvent] = []
        memory.working.formIntersection(rows.map(\.account.rawValue))
        for row in rows {
            if row.counts { memory.working.insert(row.account.rawValue) }
            else if row.state == .needsSignIn, memory.working.remove(row.account.rawValue) != nil, choices.signOut {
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
    static func low(_ row: ToolRow, _ window: Window, among rows: [ToolRow] = [], _ now: Date, _ clock: WallClock) -> AlertEvent {
        let title = "\(row.name) has \(window.percent) left"
        let span = window.name == "Weekly" ? " this week" : window.daily ? " today" : window.hourly ? " of its \(window.name)" : ""
        let outlook = window.name == row.long?.name ? row.outlook : row.outlook(.hourly, now)
        let text = if case .runsOut(let range, _) = outlook { "It may run out " + clock.stretch(range, now: now, long: true) }
            else { window.resetsAt.map { "It resets " + when($0, now, clock) } ?? "No reset time yet" }
        let instead = Suggestion.best(rows, besides: row.id, now: now)
        return AlertEvent(kind: .low, tool: row.name, percent: window.percent, title: title + span,
                          text: [text, instead?.text].compactMap { $0 }.joined(separator: ". "), instead: instead?.row.service)
    }

    /// "It may run out Friday or Saturday, about 2 days before it resets"
    static func early(_ row: ToolRow, _ window: Window, _ range: ClosedRange<Date>, _ reset: Date, _ now: Date, _ clock: WallClock) -> AlertEvent {
        // The longest limit is the tool itself. A shorter one is named.
        let what = window.name == row.long?.name || row.long == nil ? "It" : "Its " + limitName(window)
        return AlertEvent(kind: .early, tool: row.name, title: "\(row.name) may run out early",
                          text: "\(what) may run out \(clock.stretch(range, now: now, long: true)), \(Words.gap(range, reset))")
    }

    /// One model's own limit. `works` is false when the whole tool is used up.
    static func model(_ row: ToolRow, _ window: Window, works: Bool, _ now: Date, _ clock: WallClock) -> AlertEvent {
        let out = window.remaining.share <= 0
        let name = window.name.hasSuffix(" only") ? String(window.name.dropLast(5)) : window.name
        let reset = window.resetsAt.map { (out ? "Back " : "It resets ") + when($0, now, clock) } ?? "No reset time yet"
        return AlertEvent(kind: out ? .modelOut : .modelLow, tool: row.name, percent: out ? "" : window.percent,
                          title: out ? "\(name) is used up" : "\(name) has \(window.percent) left this week",
                          text: reset + (works ? ". Other \(row.name) models still work" : ""))
    }

    static func out(_ row: ToolRow, _ rows: [ToolRow], _ now: Date, _ clock: WallClock) -> AlertEvent {
        let instead = Suggestion.best(rows, besides: row.id, now: now)
        let back = row.back(.all, now).map { "Back " + when($0, now, clock) }
        let text = [back, instead?.text].compactMap { $0 }.joined(separator: ". ")
        return AlertEvent(kind: .out, tool: row.name, title: "\(row.name) is used up", text: text.isEmpty ? "No reset time yet" : text,
                          instead: instead?.row.service)
    }

    static func back(_ row: ToolRow, _ window: Window) -> AlertEvent {
        AlertEvent(kind: .back, tool: row.name, title: "\(row.name) is back", text: "Your \(limitName(window)) just reset")
    }

    private static func limitName(_ window: Window) -> String {
        window.name == "Weekly" ? "weekly limit" : window.daily ? "daily limit"
            : window.hourly ? window.name.replacingOccurrences(of: " hours", with: "-hour") + " limit"
            : window.name == "Credit" ? "credit" : "limit"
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
        AlertEvent(kind: .signedOut, tool: row.title, title: "\(row.title) signed you out",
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
            case .early: "\(count) tools may run out early"
            case .modelLow: "\(count) model limits are low"
            case .modelOut: "\(count) models are used up"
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
        return [.low(claude, week, among: tools, now, clock), .out(empty, tools, now, clock), .back(claude, week),
                .bank(claude, bank, end, now, clock), .signedOut(gemini)]
    }
}
