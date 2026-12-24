import Foundation

/// A tool the app can't read. Every number here was typed in by the person.
struct HandTool: Codable, Identifiable, Equatable, Sendable {
    enum Period: String, Codable, CaseIterable, Sendable {
        case hours = "5 hours", day = "Day", week = "Week", month = "Month"
        /// A balance that is used up, such as bought credits
        case never = "Never"

        /// Nil when the maker doesn't say.
        init?(_ limit: LibraryTool.Limit) {
            switch limit {
            case .hours: self = .hours
            case .daily: self = .day
            case .weekly: self = .week
            case .monthly: self = .month
            case .credits: self = .never
            case .unknown: return nil
            }
        }

        /// The name the same limit has on tools the app reads
        var limitName: String {
            switch self {
            case .hours: rawValue
            case .day: Window.daily
            case .week: "Weekly"
            case .month: "Monthly"
            case .never: "Balance"
            }
        }

        func after(_ date: Date, calendar: Calendar = .current) -> Date? {
            switch self {
            case .hours: date + 5 * 3600
            case .day: calendar.date(byAdding: .day, value: 1, to: date)
            case .week: calendar.date(byAdding: .day, value: 7, to: date)
            case .month: calendar.date(byAdding: .month, value: 1, to: date)
            case .never: nil
            }
        }
    }

    var id = UUID().uuidString
    var name: String
    /// LibraryTool id, for the logo. Nil for a name the library doesn't have.
    var library: String?
    var period: Period
    /// 0 to 1
    var left: Double
    /// When the person typed the number
    var setAt: Date
    var resetsAt: Date?
    var usagePage: String?

    var tool: LibraryTool? { library.flatMap(Library.tool) }
    var link: URL? { usagePage.flatMap(HandDraft.url) }

    /// The limit has started again since the number was typed, so the number says nothing any more.
    func due(_ now: Date) -> Bool { resetsAt.map { $0 <= now } ?? false }

    /// Nil once the reset time has passed. A new number is never assumed.
    func window(_ now: Date) -> Window? {
        due(now) ? nil : try? Window(period.limitName, .fraction(left), resetsAt)
    }

    func matches(_ filter: LimitFilter) -> Bool {
        switch filter {
        case .all: true
        case .hourly: period == .hours
        case .daily: period == .day
        case .weekly: period == .week
        }
    }

    /// Guards against a damaged or hand-edited settings file.
    var valid: Bool {
        !id.isEmpty && !name.isEmpty && (0...1).contains(left) && Window.sensible(setAt)
            && resetsAt.map(Window.sensible) ?? (period == .never)
    }

    static func decode(_ data: Data?) -> [HandTool] {
        struct Entry: Decodable {
            let tool: HandTool?
            init(from decoder: Decoder) { tool = try? HandTool(from: decoder) }
        }
        let list = data.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        var seen = Set<String>()
        return list.compactMap(\.tool).filter { $0.valid && seen.insert($0.id).inserted }
    }
}

/// What the form holds while the person types.
struct HandDraft: Equatable {
    private(set) var original: HandTool?
    var name: String
    var library: String?
    var period: HandTool.Period? { didSet { if period != oldValue { suggestReset() } } }
    var left = ""
    var reset: Date { didSet { resetChosen = true } }
    var usagePage: String
    private let now: Date
    /// The person set the date, so a new period must not replace it.
    private var resetChosen = false

    init(name: String, tool: LibraryTool?, now: Date) {
        self.name = tool?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
        library = tool?.id
        period = tool.flatMap { HandTool.Period($0.limit) }
        usagePage = tool?.usagePage.map(Self.short) ?? ""
        self.now = now
        reset = now
        suggestReset()
    }

    /// For changing a tool. After a reset the number starts empty and the date moves to the next one.
    init(_ tool: HandTool, now: Date) {
        original = tool
        name = tool.name; library = tool.library; period = tool.period
        usagePage = tool.usagePage.map(Self.short) ?? ""
        self.now = now
        reset = now
        if tool.due(now), let old = tool.resetsAt {
            reset = Self.next(old, tool.period, now: now)
        } else {
            left = Self.percent(tool.left)
            if let date = tool.resetsAt { reset = date; resetChosen = true } else { suggestReset() }
        }
    }

    private mutating func suggestReset() {
        guard !resetChosen else { return }
        // On the minute, because the field shows no seconds
        let start = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
        reset = period?.after(start) ?? start + 86400
        resetChosen = false
    }

    private static func next(_ old: Date, _ period: HandTool.Period, now: Date) -> Date {
        var date = old
        // Jump first, so a tool left alone for years doesn't take thousands of steps.
        if period == .hours { date += ((now.timeIntervalSince(old) / (5 * 3600)).rounded(.down)) * 5 * 3600 }
        if period == .month {
            // Counted from the first date, so the 31st stays the 31st after a short month.
            var months = 0
            while date <= now, let later = Calendar.current.date(byAdding: .month, value: months + 1, to: old) { months += 1; date = later }
        }
        while date <= now, let later = period.after(date) { date = later }
        return date
    }

    // MARK: Checks

    /// "80", "80%" and "12,5 %" all work. Nil when it isn't a number from 0 to 100.
    static func share(_ text: String) -> Double? {
        let digits = text.replacing("%", with: "").replacing(",", with: ".").trimmingCharacters(in: .whitespaces)
        guard digits.wholeMatch(of: /[0-9]{1,3}(\.[0-9]*)?/) != nil, let value = Double(digits), value <= 100 else { return nil }
        return value / 100
    }

    static func percent(_ share: Double) -> String {
        let value = (share * 1000).rounded() / 10
        return (value == value.rounded() ? "\(Int(value))" : "\(value)") + "%"
    }

    /// Only real web addresses. "perplexity.ai/settings" gets https in front.
    static func url(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["https", "http"].contains(url.scheme?.lowercased()), url.user() == nil,
              let host = url.host(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return url
    }

    static func short(_ link: String) -> String {
        link.hasPrefix("https://") ? String(link.dropFirst(link.hasPrefix("https://www.") ? 12 : 8)) : link
    }

    /// What to fix, for things already filled in. Empty fields only keep the button off.
    var problem: String? { problem(at: now) }

    /// `date` is the time now. The form can stay open for hours.
    func problem(at date: Date) -> String? {
        if !left.isEmpty, Self.share(left) == nil { return "Enter what’s left as a number from 0 to 100" }
        if period != nil, period != .never {
            if reset <= max(now, date) { return "The next reset has to be in the future" }
            if !Window.sensible(reset) { return "Check the year of the next reset" }
        }
        if !usagePage.trimmingCharacters(in: .whitespaces).isEmpty, Self.url(usagePage) == nil { return "That usage page isn’t a web address" }
        return nil
    }

    /// Nil until everything needed is there and right.
    func tool(at date: Date) -> HandTool? {
        guard problem(at: date) == nil, let period, let share = Self.share(left) else { return nil }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return HandTool(id: original?.id ?? UUID().uuidString, name: name, library: library, period: period, left: share,
                        setAt: date, resetsAt: period == .never ? nil : reset, usagePage: Self.url(usagePage)?.absoluteString)
    }
}

/// Words for tools tracked by hand.
enum HandWords {
    /// "You set this 2 days ago"
    static func age(_ tool: HandTool, now: Date, clock: WallClock = WallClock()) -> String {
        let days = max(0, -clock.distance(tool.setAt, from: now))
        return "You set this " + (days == 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago")
    }

    static func reset(_ tool: HandTool, now: Date) -> String {
        tool.period == .never ? "Doesn’t reset" : tool.window(now).map { Words.reset($0, now: now) } ?? "Needs updating"
    }

    /// "Fri 1 January, 9:00 AM", with the year when it is far away
    static func date(_ date: Date, now: Date, comma: String = ", ", clock: WallClock = WallClock()) -> String {
        let date = clock.rounded(date), far = abs(date.timeIntervalSince(now)) > 300 * 86400
        let day: Date.FormatString = "\(weekday: .abbreviated) \(day: .defaultDigits) \(month: .wide)"
        let dated: Date.FormatString = "\(weekday: .abbreviated) \(day: .defaultDigits) \(month: .wide) \(year: .defaultDigits)"
        let format = Date.VerbatimFormatStyle(format: far ? dated : day, locale: Locale(identifier: "en_GB"), timeZone: clock.zone,
                                              calendar: Calendar(identifier: .gregorian))
        let time = clock.time(date)
        return date.formatted(format) + comma + (time.contains(":") ? time : time.replacing(" ", with: ":00 "))
    }

    /// "Not in your 61% average", or nil while no average is shown
    static func outside(_ average: String?) -> String? { average.map { "Not in your " + $0 } }

    /// "Reset Fri 9 AM"
    static func passed(_ tool: HandTool, now: Date) -> String {
        "Reset " + (tool.resetsAt.map { WallClock().moment($0, now: now) } ?? "")
    }

    /// The whole row as one sentence.
    static func sentence(_ tool: HandTool, now: Date) -> String {
        guard let window = tool.window(now) else { return "\(tool.name), entered by you, needs updating, " + passed(tool, now: now).lowercasedFirst }
        return "\(tool.name), entered by you, \(window.percent) left, \(reset(tool, now: now).lowercasedFirst), \(age(tool, now: now).lowercasedFirst)"
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

extension LibraryTool {
    /// Set for the tools the app reads itself, which don't need to be typed in.
    var service: Service? {
        switch id {
        case "claude": .claude
        case "claude-duet": .duet
        case "chatgpt": .codex
        case "gemini": .gemini
        case "antigravity": .antigravity
        case "muse": .muse
        case "grok-bot": .grok
        case "github-copilot": .copilot
        default: nil
        }
    }
}

/// Tools tracked by hand stay out of `tools`, so nothing that adds up, warns or feeds the menu bar can count them.
@MainActor extension Dashboard {
    /// The ones the filter shows, in the order they were added
    var byHand: [HandTool] { prefs.byHand.filter { $0.matches(filter) } }

    /// Adds the tool, or replaces the one with the same id.
    func save(_ tool: HandTool) {
        defer { saved() }
        if let index = prefs.byHand.firstIndex(where: { $0.id == tool.id }) { prefs.byHand[index] = tool }
        else { prefs.byHand.append(tool) }
    }

    func remove(_ tool: HandTool) { prefs.byHand.removeAll { $0.id == tool.id } }

    /// "61% average", which leaves these tools out. Nil when the menu bar shows something else.
    var average: String? { prefs.mode == .average && share != nil ? menuText + " average" : nil }

    /// Said when every tool on the list is one the person fills in. Nil otherwise.
    var handOnly: (String, String)? {
        guard tools.isEmpty, !prefs.byHand.isEmpty else { return nil }
        let list = prefs.byHand, due = list.filter { $0.due(now) }
        let title = list.count == 1 ? "You update \(list[0].name) yourself" : "You update \(Words.count(list.count).lowercased()) tools yourself"
        if due.isEmpty { return (title, "Showing the numbers you entered") }
        return (title, due.count == 1 ? "\(due[0].name) needs a new number" : "\(Words.count(due.count)) tools need new numbers")
    }
}
